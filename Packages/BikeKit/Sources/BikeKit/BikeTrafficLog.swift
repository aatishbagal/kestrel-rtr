import Foundation

public struct BikeTrafficEntry: Hashable, Sendable {
    public enum Direction: String, Hashable, Sendable {
        case sent
        case received
        case event
    }

    public enum Origin: String, Hashable, Sendable {
        case mock
        case realBike
    }

    public let date: Date
    public let direction: Direction
    public let bytes: [UInt8]?
    public let note: String
    public let origin: Origin
    // Bytes that may identify the bike (serial number). Shown and exported masked by default.
    public let isIdentifying: Bool
    // Offsets of unique ID bytes, zeroed before the entry was made, so their true values never reach the log.
    public let maskedOffsets: Set<Int>
    // Set only for an owner marker, which records what the owner did and is never sent to the bike.
    public let marker: OwnerMarker?

    public init(date: Date = .now, direction: Direction, bytes: [UInt8]? = nil, note: String, origin: Origin, isIdentifying: Bool = false, maskedOffsets: Set<Int> = [], marker: OwnerMarker? = nil) {
        self.date = date
        self.direction = direction
        self.bytes = bytes
        self.note = note
        self.origin = origin
        self.isIdentifying = isIdentifying
        self.maskedOffsets = maskedOffsets
        self.marker = marker
    }
}

@MainActor
public protocol BikeTrafficLogging: BikeService {
    func trafficUpdates() -> AsyncStream<BikeTrafficEntry>
}

// Each consumer gets its own buffer. R.3 measured about 24 entries a second from the real bike with every
// heartbeat logged; 4,000 entries cover more than 160 s of consumer lag at that rate (the 0.17.0 log lagged
// up to 18 s). If a consumer ever falls further behind, the oldest entries are dropped and a notice with the
// count is sent as soon as there is room again. Session chunks are recorded separately and never dropped.
@MainActor
final class TrafficBroadcaster {
    nonisolated static let bufferLimit = 4_000

    private var continuations: [UUID: AsyncStream<BikeTrafficEntry>.Continuation] = [:]
    private var dropped: [UUID: Int] = [:]

    func updates() -> AsyncStream<BikeTrafficEntry> {
        let (stream, continuation) = AsyncStream.makeStream(of: BikeTrafficEntry.self, bufferingPolicy: .bufferingNewest(Self.bufferLimit))
        let id = UUID()
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.continuations[id] = nil
                self?.dropped[id] = nil
            }
        }
        return stream
    }

    func send(_ entry: BikeTrafficEntry) {
        for (id, continuation) in continuations {
            switch continuation.yield(entry) {
            case .dropped:
                dropped[id, default: 0] += 1
            case .enqueued(let remaining) where remaining > 0:
                if let count = dropped[id], count > 0 {
                    dropped[id] = 0
                    continuation.yield(Self.dropNotice(count, after: entry))
                }
            default:
                break
            }
        }
    }

    static func dropNotice(_ count: Int, after entry: BikeTrafficEntry) -> BikeTrafficEntry {
        BikeTrafficEntry(
            date: entry.date,
            direction: .event,
            note: "Log fell behind: \(count) earlier \(count == 1 ? "entry was" : "entries were") dropped before reaching the log. Session bytes are unaffected.",
            origin: entry.origin
        )
    }
}

@MainActor
final class StatusBroadcaster {
    private var continuations: [UUID: AsyncStream<BikeStatus>.Continuation] = [:]

    func updates(startingWith status: BikeStatus) -> AsyncStream<BikeStatus> {
        let (stream, continuation) = AsyncStream.makeStream(of: BikeStatus.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.continuations[id] = nil
            }
        }
        continuation.yield(status)
        return stream
    }

    func send(_ status: BikeStatus) {
        for continuation in continuations.values {
            continuation.yield(status)
        }
    }
}

public enum BikeIdentifierMask {
    public static let maskCharacter: Character = "•"
    public static let namePrefix = "TVS"

    public static func isBikeName(_ name: String?) -> Bool {
        name?.hasPrefix(namePrefix) ?? false
    }

    // "TVS" followed by one mask character per remaining character, so the digits never show.
    public static func maskedName(_ name: String) -> String {
        guard name.hasPrefix(namePrefix) else { return String(repeating: maskCharacter, count: name.count) }
        return namePrefix + String(repeating: maskCharacter, count: name.count - namePrefix.count)
    }

    public static func maskedText(_ text: String) -> String {
        String(text.map { $0.isLetter || $0.isNumber ? maskCharacter : $0 })
    }

    public static let maskedByteHex = "XX"

    public static func masked(_ bytes: [UInt8], at offsets: Set<Int>) -> [UInt8] {
        bytes.enumerated().map { offsets.contains($0.offset) ? 0 : $0.element }
    }

    // Space-separated hex, with "XX" for each masked byte.
    public static func hex(_ bytes: some Collection<UInt8>, masking offsets: Set<Int>, startingAt first: Int = 0) -> String {
        bytes.enumerated()
            .map { offsets.contains(first + $0.offset) ? maskedByteHex : String(format: "%02X", $0.element) }
            .joined(separator: " ")
    }
}
