import BikeProtocol
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// The packet log as a JSON file, written only when the share sheet asks for it.
nonisolated struct CaptureExport: Transferable {
    struct Document: Codable, Equatable {
        struct Entry: Codable, Equatable {
            let timestamp: Date
            let direction: PacketCapture.Direction
            let hex: String?
            let note: String
        }

        let synthetic: Bool
        let exportedAt: Date
        let entries: [Entry]
    }

    let entries: [PacketCapture.Entry]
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
        return "Kestrel capture \(stamp).json"
    }

    var document: Document {
        Document(
            synthetic: true,
            exportedAt: exportedAt,
            entries: entries.map { Document.Entry(timestamp: $0.date, direction: $0.direction, hex: $0.packet?.hex, note: $0.note) }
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
