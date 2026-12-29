import BikeKit
import FuelKit
import Foundation

nonisolated enum FuelPreferences {
    static let tankCapacityLitres = 12.0

    static var defaultCurrencyCode: String {
        Locale.current.currency?.identifier ?? "USD"
    }
}

// How fuel values read on screen, in the phone's own number and currency formats.
nonisolated enum FuelText {
    static func economy(_ kmPerLitre: Double?) -> String {
        kmPerLitre.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—"
    }

    static func litres(_ litres: Double) -> String {
        litres.formatted(.number.precision(.fractionLength(0...2)))
    }

    static func distance(_ km: Double) -> String {
        km.formatted(.number.precision(.fractionLength(0...1)))
    }

    static func money(_ amount: Double?, code: String) -> String {
        amount.map { $0.formatted(.currency(code: code)) } ?? "—"
    }

    // For tiles too narrow for the decimals.
    static func roundedMoney(_ amount: Double?, code: String) -> String {
        amount.map { $0.formatted(.currency(code: code).precision(.fractionLength(0))) } ?? "—"
    }

    // For a text field: the phone's decimal mark and no grouping.
    static func editable(_ value: Double, places: Int, locale: Locale = .current) -> String {
        value
            .formatted(.number.precision(.fractionLength(0...places)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
            .replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
    }

    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    static func share(_ share: Double?) -> String {
        share.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—"
    }

    static func count(_ count: Int, _ singular: String, _ plural: String) -> String {
        "\(count.formatted()) \(count == 1 ? singular : plural)"
    }

    static func rangeBasis(_ estimate: FuelRangeEstimate) -> String {
        let source = switch estimate.distanceBasis {
        case .odometer: "the bike's odometer"
        case .rides: "recorded rides"
        }
        let tanks = estimate.tanksUsed == 1 ? "1 tank" : "\(estimate.tanksUsed) tanks"
        return "From your last full fill and \(source), \(tanks) of data"
    }

    static func odometerCaption(_ suggestion: OdometerSuggestion, now: Date) -> String {
        switch suggestion {
        case .bike(let reading):
            let isToday = Calendar.current.isDate(reading.readAt, inSameDayAs: now)
            let time = reading.readAt.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened)
            return "From the bike, \(time)"
        case .lastFillPlusRides:
            return "From your last fill-up and the rides recorded since"
        }
    }
}

enum FuelOdometer {
    // The live value while the bike is connected, otherwise the last one it sent to this phone.
    static func reading(status: BikeStatus, lastKnown: LastKnownBike?, connection: BikeConnectionManagerState?, now: Date = .now) -> OdometerReading? {
        let isLive = switch connection {
        case nil, .demoData: status.connection == .connected
        case .some(let state): state.isConnected
        }
        if isLive, let km = status.telemetry?.odometerKm {
            return OdometerReading(km: km, readAt: now)
        }
        guard let lastKnown, let km = lastKnown.odometerKm else { return nil }
        return OdometerReading(km: km, readAt: lastKnown.odometerReadAt ?? lastKnown.seenAt)
    }
}
