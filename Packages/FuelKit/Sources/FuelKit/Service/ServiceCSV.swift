import Foundation

// CSV text for the service log, oldest first, one row per entry. Numbers always use a dot and no grouping,
// whatever the phone's language. The names of one entry share a cell, separated by semicolons.
public enum ServiceCSV {
    public static let header = [
        "id", "date", "odometer_km", "services", "total_cost", "currency", "notes", "created_at",
    ]

    public static func plain(_ records: [ServiceLogRecord], currencyCode: String, timeZone: TimeZone = .current) -> String {
        let timestamp = Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: timeZone)
        return FuelCSV.document(header, records.chronological().map { record in
            [
                record.id.uuidString,
                record.date.formatted(timestamp),
                FuelCSV.decimal(record.odometerKm, places: 1),
                record.serviceNames.joined(separator: ServiceNames.exportSeparator + " "),
                record.totalCost.map { FuelCSV.decimal($0, places: 2) } ?? "",
                record.totalCost == nil ? "" : currencyCode,
                record.notes ?? "",
                record.createdAt.formatted(timestamp),
            ]
        })
    }
}
