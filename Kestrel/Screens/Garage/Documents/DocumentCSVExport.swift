import CoreTransferable
import FuelKit
import Foundation
import UniformTypeIdentifiers

// The documents list as a CSV file, written only when the share sheet asks for it. It holds no document numbers,
// providers or scans.
nonisolated struct DocumentCSVExport: Transferable {
    let documents: [DocumentRecord]
    let currencyCode: String
    let isDemo: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            SentTransferredFile(try export.write())
        }
    }

    var fileName: String {
        isDemo ? "Kestrel demo documents.csv" : "Kestrel documents.csv"
    }

    var contents: String {
        DocumentCSV.plain(documents, currencyCode: currencyCode)
    }

    func write() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Documents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: fileName)
        try Data(contents.utf8).write(to: url, options: .atomic)
        return url
    }
}
