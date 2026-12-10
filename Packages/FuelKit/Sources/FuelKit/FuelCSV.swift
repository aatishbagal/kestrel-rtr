import Foundation

// CSV text for the fill-ups, oldest first. Numbers always use a dot and no grouping, whatever the
// phone's language.
public enum FuelCSV {
    public static let plainHeader = [
        "id", "date", "litres", "total_cost", "price_per_litre", "currency", "odometer_km",
        "full_tank", "missed_previous_fill", "brand", "notes", "created_at",
    ]

    // The commonly documented Fuelly import columns. Not verified against Fuelly's own import page,
    // which refused to be read when this was written.
    public static let fuellyHeader = [
        "fuelup_date", "odometer", "litres", "price", "partial_fuelup", "missed_fuelup", "brand", "notes",
    ]

    public static func plain(_ fills: [FuelFillRecord], currencyCode: String, timeZone: TimeZone = .current) -> String {
        let timestamp = Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: timeZone)
        return document(plainHeader, fills.chronological().map { fill in
            [
                fill.id.uuidString,
                fill.date.formatted(timestamp),
                decimal(fill.litres, places: 3),
                fill.totalCost.map { decimal($0, places: 2) } ?? "",
                fill.pricePerLitre.map { decimal($0, places: 3) } ?? "",
                fill.totalCost == nil ? "" : currencyCode,
                decimal(fill.odometerKm, places: 1),
                String(fill.isFullTank),
                String(fill.missedPreviousFill),
                fill.brand ?? "",
                fill.notes ?? "",
                fill.createdAt.formatted(timestamp),
            ]
        })
    }

    public static func fuelly(_ fills: [FuelFillRecord], timeZone: TimeZone = .current) -> String {
        let day = Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
        return document(fuellyHeader, fills.chronological().map { fill in
            [
                fill.date.formatted(day),
                decimal(fill.odometerKm, places: 1),
                decimal(fill.litres, places: 3),
                fill.pricePerLitre.map { decimal($0, places: 3) } ?? "",
                fill.isFullTank ? "0" : "1",
                fill.missedPreviousFill ? "1" : "0",
                fill.brand ?? "",
                fill.notes ?? "",
            ]
        })
    }

    // Quoted only when needed, with quotes doubled (RFC 4180).
    static func field(_ value: String) -> String {
        let needsQuotes = value.unicodeScalars.contains { ",\"\r\n".unicodeScalars.contains($0) }
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func decimal(_ value: Double, places: Int) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(0...places))
                .grouping(.never)
                .locale(Locale(identifier: "en_US_POSIX"))
        )
    }

    private static func document(_ header: [String], _ rows: [[String]]) -> String {
        ([header] + rows).map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
}
