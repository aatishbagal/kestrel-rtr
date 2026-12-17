import Foundation

// Shared by the app and the Live Activity so both show distances the same way.
public enum RideActivityFormatting {
    public static let kilometreThreshold = 1000.0
    public static let wholeKilometreThreshold = 100_000.0
    public static let shownMetreStep = 10.0
    public static let unknown = "—"

    // The ride screen's distance: whole metres under 1 km, then kilometres to one decimal.
    public static func rideDistance(_ metres: Double, locale: Locale = .current) -> String {
        let measurement = Measurement(value: metres, unit: UnitLength.meters)
        if metres < kilometreThreshold {
            return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
        }
        return measurement.converted(to: .kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))).locale(locale))
    }

    // The same distance as rideDistance, split so the number and its unit can be styled apart.
    public static func rideDistanceParts(_ metres: Double, locale: Locale = .current) -> (value: String, unit: String) {
        if metres < kilometreThreshold {
            return (max(metres, 0).formatted(.number.precision(.fractionLength(0)).locale(locale)), UnitLength.meters.symbol)
        }
        return ((metres / 1000).formatted(.number.precision(.fractionLength(1)).locale(locale)), UnitLength.kilometers.symbol)
    }

    // Navigation distances: rounded to 10 m, kilometres to one decimal up to 100 km.
    public static func guidanceDistance(_ metres: Double, locale: Locale = .current) -> String {
        let rounded = (max(metres, 0) / shownMetreStep).rounded() * shownMetreStep
        let style = Measurement<UnitLength>.FormatStyle.self
        if rounded < kilometreThreshold {
            return Measurement(value: rounded, unit: UnitLength.meters)
                .formatted(style.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
        }
        let kilometres = Measurement(value: rounded, unit: UnitLength.meters).converted(to: .kilometers)
        let digits = rounded < wholeKilometreThreshold ? 1 : 0
        return kilometres
            .formatted(style.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(digits))).locale(locale))
    }

    // The same distance as guidanceDistance, split so the number and its unit can be styled apart.
    public static func guidanceDistanceParts(_ metres: Double, locale: Locale = .current) -> (value: String, unit: String) {
        let rounded = (max(metres, 0) / shownMetreStep).rounded() * shownMetreStep
        if rounded < kilometreThreshold {
            return (rounded.formatted(.number.precision(.fractionLength(0)).locale(locale)), UnitLength.meters.symbol)
        }
        let digits = rounded < wholeKilometreThreshold ? 1 : 0
        return ((rounded / 1000).formatted(.number.precision(.fractionLength(digits)).locale(locale)), UnitLength.kilometers.symbol)
    }

    public static func speedNumber(_ kmh: Double?) -> String {
        guard let kmh, kmh.isFinite, kmh > 0 else { return unknown }
        return Int(kmh.rounded()).formatted()
    }

    public static func arrivalTime(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }
}
