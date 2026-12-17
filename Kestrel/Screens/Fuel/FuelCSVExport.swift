import CoreTransferable
import FuelKit
import Foundation
import UniformTypeIdentifiers

// The fill-ups as a CSV file, written only when the share sheet asks for it.
nonisolated struct FuelCSVExport: Transferable {
    enum Format {
        case allFields
        case fuelly
    }

    let format: Format
    let fills: [FuelFillRecord]
    let currencyCode: String
    let isDemo: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            SentTransferredFile(try export.write())
        }
    }

    var fileName: String {
        let source = isDemo ? "demo fuel log" : "fuel log"
        let kind = format == .fuelly ? " for Fuelly" : ""
        return "Kestrel \(source)\(kind).csv"
    }

    var contents: String {
        switch format {
        case .allFields: FuelCSV.plain(fills, currencyCode: currencyCode)
        case .fuelly: FuelCSV.fuelly(fills)
        }
    }

    func write() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "FuelLog", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: fileName)
        try Data(contents.utf8).write(to: url, options: .atomic)
        return url
    }
}
