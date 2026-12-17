import Foundation

// CSV text for the documents list, the first to expire first. Document numbers, providers, the text of notes and
// scans are never part of it.
public enum DocumentCSV {
    public static let fileName = "documents.csv"

    public static let header = [
        "kind", "custom_name", "issue_date", "expiry_date", "cost", "currency", "has_notes",
    ]

    public static func plain(_ documents: [DocumentRecord], currencyCode: String, timeZone: TimeZone = .current) -> String {
        let day = Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
        return FuelCSV.document(header, documents.byExpiry().map { document in
            [
                document.kind.rawValue,
                document.kind == .custom ? document.customName ?? "" : "",
                document.issueDate?.formatted(day) ?? "",
                document.expiryDate.formatted(day),
                document.cost.map { FuelCSV.decimal($0, places: 2) } ?? "",
                document.cost == nil ? "" : currencyCode,
                String(document.hasNotes),
            ]
        })
    }
}
