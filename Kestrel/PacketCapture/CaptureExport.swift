import BikeProtocol
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// The traffic log as a JSON file, written only when the share sheet asks for it. Bytes that may identify
// the bike are left out unless the developer turns redaction off.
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

        // True only when every entry came from the mock.
        let synthetic: Bool
        let containsRealBikeData: Bool
        let identifiersRedacted: Bool
        let exportedAt: Date
        let entries: [Entry]
    }

    let entries: [PacketCapture.Entry]
    var redactsIdentifiers = true
    var exportedAt = Date.now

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
        let kind = entries.contains { !$0.isSynthetic } ? "real bike capture" : "capture"
        return "Kestrel \(kind) \(stamp).json"
    }

    var document: Document {
        Document(
            synthetic: entries.allSatisfy(\.isSynthetic),
            containsRealBikeData: entries.contains { !$0.isSynthetic },
            identifiersRedacted: redactsIdentifiers,
            exportedAt: exportedAt,
            entries: entries.map { entry in
                let redacted = redactsIdentifiers && entry.isIdentifying
                return Document.Entry(
                    timestamp: entry.date,
                    direction: entry.direction,
                    source: entry.origin,
                    synthetic: entry.isSynthetic,
                    hex: redacted ? nil : entry.bytes.map { Packet.hex($0) },
                    byteCount: entry.bytes?.count,
                    redacted: redacted,
                    note: entry.note
                )
            }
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
