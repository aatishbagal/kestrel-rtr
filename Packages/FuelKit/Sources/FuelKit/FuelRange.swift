import Foundation

// A computed estimate of how far the fuel left will go. The bike sends no range and no litres.
public struct FuelRangeEstimate: Hashable, Sendable {
    public enum DistanceBasis: Hashable, Sendable {
        case odometer
        case rides
    }

    public var rangeKm: Double
    public var remainingLitres: Double
    public var distanceSinceFillKm: Double
    public var distanceBasis: DistanceBasis
    public var tanksUsed: Int
    public var kmPerLitre: Double
    public var lastFullFillDate: Date
    // Partial fill-ups since the last full one. Their litres are not counted, so the estimate reads low.
    public var uncountedTopUps: Int

    // Rounded down, so the estimate never promises a kilometre more than it computed.
    public var wholeKm: Int {
        Int((rangeKm + 0.000_001).rounded(.down))
    }

    // Nil without a full fill-up and at least one valid tank to take the economy from.
    public static func estimate(
        fills: [FuelFillRecord],
        odometer: OdometerReading?,
        rides: [FuelRide],
        tankCapacityLitres: Double,
        reserveLitres: Double? = nil
    ) -> FuelRangeEstimate? {
        let ordered = fills.chronological()
        let statistics = FuelStatistics(fills: ordered)
        guard tankCapacityLitres > 0,
              let economy = statistics.overallKmPerLitre,
              let fullIndex = ordered.lastIndex(where: \.isFullTank) else { return nil }
        let fill = ordered[fullIndex]

        let distance: Double
        let basis: DistanceBasis
        if let odometer, odometer.isSince(fill) {
            distance = odometer.km - fill.odometerKm
            basis = .odometer
        } else {
            distance = rides.distanceKm(since: fill.date)
            basis = .rides
        }

        let remaining = max(tankCapacityLitres - distance / economy, 0)
        let usable = max(remaining - max(reserveLitres ?? 0, 0), 0)
        return FuelRangeEstimate(
            rangeKm: usable * economy,
            remainingLitres: remaining,
            distanceSinceFillKm: distance,
            distanceBasis: basis,
            tanksUsed: statistics.tanks.count,
            kmPerLitre: economy,
            lastFullFillDate: fill.date,
            uncountedTopUps: ordered.count - fullIndex - 1
        )
    }
}

// The odometer value offered when a fill-up is added. It is always editable.
public enum OdometerSuggestion: Hashable, Sendable {
    case bike(OdometerReading)
    case lastFillPlusRides(km: Double)

    public var km: Double {
        switch self {
        case .bike(let reading): reading.km
        case .lastFillPlusRides(let km): km
        }
    }

    public static func suggest(odometer: OdometerReading?, fills: [FuelFillRecord], rides: [FuelRide]) -> OdometerSuggestion? {
        let last = fills.chronological().last
        if let odometer, odometer.km > 0, last.map({ odometer.isSince($0) }) ?? true {
            return .bike(odometer)
        }
        guard let last else { return nil }
        let km = last.odometerKm + rides.distanceKm(since: last.date)
        return .lastFillPlusRides(km: (km * 10).rounded() / 10)
    }
}

extension OdometerReading {
    // A value read before the fill-up, or below its odometer, says nothing about the distance since.
    fileprivate func isSince(_ fill: FuelFillRecord) -> Bool {
        readAt >= fill.date && km >= fill.odometerKm
    }
}

extension Array where Element == FuelRide {
    fileprivate func distanceKm(since date: Date) -> Double {
        filter { $0.startDate >= date }.reduce(0) { $0 + $1.distanceKm }
    }
}
