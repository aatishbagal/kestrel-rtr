import Foundation

// A ride as CSV: one header row, then one row per sample, oldest first. Empty cells for values that were
// not recorded. Quoting and line endings follow RFC 4180.
public enum RideLogCSV {
    public static func document(_ ride: RideLogRide) -> String {
        let rows = RideLogColumns.rows(for: ride)
        var text = ""
        text.reserveCapacity((rows.count + 1) * 120)
        text += RideLogColumns.keys.map(field).joined(separator: ",") + "\r\n"
        for row in rows {
            text += row.map(cell).joined(separator: ",") + "\r\n"
        }
        return text
    }

    private static func cell(_ cell: RideLogColumns.Cell) -> String {
        switch cell {
        case .text(let value): field(value)
        case .number(let value): value
        case .empty: ""
        }
    }

    // Quoted only when needed, with quotes doubled.
    static func field(_ value: String) -> String {
        let needsQuotes = value.unicodeScalars.contains { ",\"\r\n".unicodeScalars.contains($0) }
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
