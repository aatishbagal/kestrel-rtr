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
    // Bytes that may identify the bike (serial number, unique ID record). Shown and exported masked by default.
    public let isIdentifying: Bool

    public init(date: Date = .now, direction: Direction, bytes: [UInt8]? = nil, note: String, origin: Origin, isIdentifying: Bool = false) {
        self.date = date
        self.direction = direction
        self.bytes = bytes
        self.note = note
        self.origin = origin
        self.isIdentifying = isIdentifying
    }
}

@MainActor
public protocol BikeTrafficLogging: BikeService {
    func trafficUpdates() -> AsyncStream<BikeTrafficEntry>
}

@MainActor
final class TrafficBroadcaster {
    private var continuations: [UUID: AsyncStream<BikeTrafficEntry>.Continuation] = [:]

    func updates() -> AsyncStream<BikeTrafficEntry> {
        let (stream, continuation) = AsyncStream.makeStream(of: BikeTrafficEntry.self, bufferingPolicy: .bufferingNewest(500))
        let id = UUID()
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.continuations[id] = nil
            }
        }
        return stream
    }

    func send(_ entry: BikeTrafficEntry) {
        for continuation in continuations.values {
            continuation.yield(entry)
        }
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
}
