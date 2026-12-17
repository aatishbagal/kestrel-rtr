import CoreTransferable
import FuelKit
import Foundation
import UniformTypeIdentifiers

// The service log as a CSV file, written only when the share sheet asks for it.
nonisolated struct ServiceCSVExport: Transferable {
    let records: [ServiceLogRecord]
    let currencyCode: String
    let isDemo: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            SentTransferredFile(try export.write())
        }
    }

    var fileName: String {
        isDemo ? "Kestrel demo service log.csv" : "Kestrel service log.csv"
    }

    var contents: String {
        ServiceCSV.plain(records, currencyCode: currencyCode)
    }

    func write() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "FuelLog", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: fileName)
        try Data(contents.utf8).write(to: url, options: .atomic)
        return url
    }
}
