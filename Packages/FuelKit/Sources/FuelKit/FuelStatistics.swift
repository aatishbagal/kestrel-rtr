import Foundation

// The stretch between two full fill-ups: the only distance over which the fuel used is known.
public struct FuelTank: Hashable, Sendable, Identifiable {
    // The full fill-up that closed the tank.
    public var id: UUID
    public var startDate: Date
    public var endDate: Date
    public var distanceKm: Double
    public var litres: Double
    // Nil when any fill-up in the tank has no cost.
    public var cost: Double?
    // Over the rides recorded between the two full fill-ups. Nil when none were recorded.
    public var averageRideSpeedKmh: Double?

    public var kmPerLitre: Double {
        distanceKm / litres
    }
}

public struct FuelStatistics: Hashable, Sendable {
    // Oldest first, valid tanks only.
    public var tanks: [FuelTank]
    private var fills: [FuelFillRecord]

    public init(fills: [FuelFillRecord], rides: [FuelRide] = []) {
        let ordered = fills.chronological()
        self.fills = ordered
        tanks = Self.tanks(in: ordered, rides: rides)
    }

    public var overallKmPerLitre: Double? {
        let litres = tanks.reduce(0) { $0 + $1.litres }
        guard litres > 0 else { return nil }
        return tanks.reduce(0) { $0 + $1.distanceKm } / litres
    }

    public var lastTank: FuelTank? {
        tanks.last
    }

    public var bestTank: FuelTank? {
        tanks.max { $0.kmPerLitre < $1.kmPerLitre }
    }

    public var worstTank: FuelTank? {
        tanks.min { $0.kmPerLitre < $1.kmPerLitre }
    }

    // Over the tanks whose every fill-up has a cost.
    public var costPerKm: Double? {
        let priced = tanks.compactMap { tank in tank.cost.map { (cost: $0, distance: tank.distanceKm) } }
        let distance = priced.reduce(0) { $0 + $1.distance }
        guard distance > 0 else { return nil }
        return priced.reduce(0) { $0 + $1.cost } / distance
    }

    public func tank(closedBy fillID: UUID) -> FuelTank? {
        tanks.first { $0.id == fillID }
    }

    // Money spent per calendar month, over every fill-up with a cost, valid tank or not.
    public func monthlySpend(calendar: Calendar = .current) -> [Date: Double] {
        fills.reduce(into: [:]) { totals, fill in
            guard let cost = fill.totalCost, let month = calendar.dateInterval(of: .month, for: fill.date)?.start else { return }
            totals[month, default: 0] += cost
        }
    }

    public func spend(inMonthOf date: Date, calendar: Calendar = .current) -> Double? {
        calendar.dateInterval(of: .month, for: date).flatMap { monthlySpend(calendar: calendar)[$0.start] }
    }

    // A tank is skipped when a fill-up in it follows a missed one, the odometer goes backwards, or no
    // distance was covered. Partial fill-ups add their litres to the tank they fall in.
    private static func tanks(in fills: [FuelFillRecord], rides: [FuelRide]) -> [FuelTank] {
        let fullIndices = fills.indices.filter { fills[$0].isFullTank }
        return zip(fullIndices, fullIndices.dropFirst()).compactMap { start, end in
            let span = fills[start...end]
            let added = span.dropFirst()
            let distance = fills[end].odometerKm - fills[start].odometerKm
            let litres = added.reduce(0) { $0 + $1.litres }
            guard !added.contains(where: \.missedPreviousFill),
                  zip(span, added).allSatisfy({ $0.odometerKm <= $1.odometerKm }),
                  distance > 0, litres > 0 else { return nil }
            let costs = added.compactMap(\.totalCost)
            return FuelTank(
                id: fills[end].id,
                startDate: fills[start].date,
                endDate: fills[end].date,
                distanceKm: distance,
                litres: litres,
                cost: costs.count == added.count ? costs.reduce(0, +) : nil,
                averageRideSpeedKmh: averageSpeed(of: rides, after: fills[start].date, through: fills[end].date)
            )
        }
    }

    private static func averageSpeed(of rides: [FuelRide], after start: Date, through end: Date) -> Double? {
        let inTank = rides.filter { $0.startDate > start && $0.startDate <= end && $0.movingSeconds > 0 }
        let seconds = inTank.reduce(0) { $0 + $1.movingSeconds }
        guard seconds > 0 else { return nil }
        return inTank.reduce(0) { $0 + $1.distanceKm } / (seconds / 3600)
    }
}
