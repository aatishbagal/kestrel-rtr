import Foundation

// The rules for what a fill-up may be saved with, and how typed numbers are read.
public enum FuelEntry {
    // Reads what a decimal pad types, with either a dot or a comma as the decimal mark.
    public static func number(_ text: String) -> Double? {
        let normalised = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !normalised.isEmpty, normalised.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return Double(normalised)
    }

    public static func positive(_ text: String) -> Double? {
        number(text).flatMap { $0 > 0 ? $0 : nil }
    }

    // The fill-up before this date, which the odometer is checked against.
    public static func previousFill(before date: Date, in fills: [FuelFillRecord], excluding id: UUID? = nil) -> FuelFillRecord? {
        fills.chronological().last { $0.id != id && $0.date <= date }
    }

    // Saving an odometer below the previous fill-up's needs the rider to confirm it.
    public static func isOdometerBelowPrevious(_ km: Double, date: Date, in fills: [FuelFillRecord], excluding id: UUID? = nil) -> Bool {
        previousFill(before: date, in: fills, excluding: id).map { km < $0.odometerKm } ?? false
    }

    public static func totalCost(pricePerLitre: Double, litres: Double) -> Double {
        (pricePerLitre * litres * 100).rounded() / 100
    }
}
