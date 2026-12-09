import BikeKit
import BikeProtocol
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// The traffic log and the write trial sessions as a JSON file, written only when the share sheet asks for
// it. Bytes that may identify the bike are left out unless the developer turns redaction off. Unique ID
// bytes are masked as XX before they reach the log, so they never appear, whatever the setting.
nonisolated struct CaptureExport: Transferable {
    struct Document: Codable, Equatable {
        struct Entry: Codable, Equatable {
            let timestamp: Date
            let direction: PacketCapture.Direction
            let source: PacketCapture.Origin
            let synthetic: Bool
            let hex: String?
            let byteCount: Int?
            let redacted: Bool
            let note: String
        }

        struct App: Codable, Equatable {
            let version: String
            let build: String
        }

        struct WriteTrialSession: Codable, Equatable {
            struct Write: Codable, Equatable {
                let step: String
                let hex: String
                let time: Date
                let characteristic: String
                let sent: Bool
                let outcome: String
            }

            struct Window: Codable, Equatable {
                let window: Int
                let afterStep: String
                let openedAt: Date
                let closedAt: Date?
                let cutShort: Bool
            }

            struct Chunk: Codable, Equatable {
                let hex: String?
                let byteCount: Int
                let time: Date
                let window: Int?
                let redacted: Bool
            }

            struct Field: Codable, Equatable {
                let tag: String
                let value: String
                let rawHex: String?
                let redacted: Bool
                let updatedAt: Date
            }

            struct OwnerNote: Codable, Equatable {
                let step: String
                let bluetoothIconOnCluster: BikeTrialAnswer
                let telemetryStarted: BikeTrialAnswer
                let connectionMessageOnCluster: BikeTrialAnswer
                let greetingOnCluster: BikeTrialAnswer
                let batteryIndicatorOnCluster: BikeTrialAnswer
            }

            let session: Int
            let source: PacketCapture.Origin
            let startedAt: Date
            let endedAt: Date?
            let connectedSeconds: Double
            let networkClassSent: [UInt8]
            let writes: [Write]
            let windows: [Window]
            let received: [Chunk]
            let receivedDroppedOverLimit: Int
            let decodedFields: [Field]
            let ownerNotes: [OwnerNote]
            let stoppedBecause: String?
            let disconnectReason: String?
        }

        // True only when every entry came from the mock.
        let synthetic: Bool
        let containsRealBikeData: Bool
        let identifiersRedacted: Bool
        let exportedAt: Date
        let app: App
        let source: PacketCapture.Origin
        let entries: [Entry]
        let writeTrial: [WriteTrialSession]
    }

    let entries: [PacketCapture.Entry]
    var redactsIdentifiers = true
    var exportedAt = Date.now
    var source = BikeSource.mock
    var trialSessions: [BikeWriteTrialSession] = []
    var app = Document.App(
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
        build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
    )

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { export in
            SentTransferredFile(try export.write())
        }
    }

    var fileName: String {
        let stamp = exportedAt.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
            timeZone: .current,
            calendar: Calendar(identifier: .gregorian)
        ))
        let kind = containsRealBikeData ? "real bike capture" : "capture"
        return "Kestrel \(kind) \(stamp).json"
    }

    private var containsRealBikeData: Bool {
        entries.contains { !$0.isSynthetic } || !trialSessions.isEmpty
    }

    var document: Document {
        Document(
            synthetic: !containsRealBikeData,
            containsRealBikeData: containsRealBikeData,
            identifiersRedacted: redactsIdentifiers,
            exportedAt: exportedAt,
            app: app,
            source: source == .mock ? .mock : .realBike,
            entries: entries.map { entry in
                let redacted = redactsIdentifiers && entry.isIdentifying
                return Document.Entry(
                    timestamp: entry.date,
                    direction: entry.direction,
                    source: entry.origin,
                    synthetic: entry.isSynthetic,
                    hex: redacted ? nil : entry.bytes.map { BikeIdentifierMask.hex($0, masking: entry.maskedOffsets) },
                    byteCount: entry.bytes?.count,
                    redacted: redacted,
                    note: entry.note
                )
            },
            writeTrial: trialSessions.map(exported)
        )
    }

    private func exported(_ session: BikeWriteTrialSession) -> Document.WriteTrialSession {
        Document.WriteTrialSession(
            session: session.id,
            source: .realBike,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            connectedSeconds: (session.connectedSeconds(at: exportedAt) * 1000).rounded() / 1000,
            networkClassSent: session.networkClassesSent.map(\.rawValue),
            writes: session.writes.map {
                .init(step: $0.step.code, hex: Packet.hex($0.bytes), time: $0.date, characteristic: $0.characteristic, sent: $0.accepted, outcome: $0.outcome)
            },
            windows: session.windows.map {
                .init(window: $0.id, afterStep: $0.step.code, openedAt: $0.startedAt, closedAt: $0.closedAt, cutShort: $0.endedEarly)
            },
            received: session.received.map { chunk in
                let redacted = redactsIdentifiers && chunk.isIdentifying
                return .init(hex: redacted ? nil : chunk.maskedHex, byteCount: chunk.bytes.count, time: chunk.receivedAt, window: chunk.window, redacted: redacted)
            },
            receivedDroppedOverLimit: session.droppedChunks,
            decodedFields: session.decoded.values.sorted { $0.tag.rawValue < $1.tag.rawValue }.map { field in
                let redacted = redactsIdentifiers && field.isIdentifying
                return .init(
                    tag: N112Record.tagHex(field.tag),
                    value: field.value,
                    rawHex: redacted ? nil : field.maskedHex,
                    redacted: redacted,
                    updatedAt: field.updatedAt
                )
            },
            ownerNotes: session.stepsSent.sorted().map { step in
                let observation = session.observations[step] ?? BikeTrialObservation()
                return .init(
                    step: step.code,
                    bluetoothIconOnCluster: observation.bluetoothIcon,
                    telemetryStarted: observation.telemetryStarted,
                    connectionMessageOnCluster: observation.connectionMessage,
                    greetingOnCluster: observation.greeting,
                    batteryIndicatorOnCluster: observation.batteryIndicator
                )
            },
            stoppedBecause: session.haltReason,
            disconnectReason: session.disconnectReason
        )
    }

    func data() throws -> Data {
        try Self.encoder.encode(document)
    }

    func write() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Captures", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: fileName, directoryHint: .notDirectory)
        try data().write(to: url, options: .atomic)
        return url
    }

    static let timestampStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current)

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(timestampStyle))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: timestampStyle)
        }
        return decoder
    }()
}
