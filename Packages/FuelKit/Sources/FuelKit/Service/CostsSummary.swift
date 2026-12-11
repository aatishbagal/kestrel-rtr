import Foundation

// Money spent on fuel and on service, over every record with a cost.
public struct CostsSummary: Hashable, Sendable {
    public var fuelTotal: Double
    public var serviceTotal: Double
    public var thisYear: Double
    public var lastTwelveMonths: Double
    // The total over the odometer span of all records, fill-ups and service alike. Nil when the span is zero
    // or negative, or nothing has a cost.
    public var costPerKm: Double?
    // False when no record has a cost, so there is nothing to show.
    public var hasData: Bool

    public var total: Double {
        fuelTotal + serviceTotal
    }

    // Shares of the total, 0 to 1. Nil while the total is zero.
    public var fuelShare: Double? {
        total > 0 ? fuelTotal / total : nil
    }

    public var serviceShare: Double? {
        total > 0 ? serviceTotal / total : nil
    }

    public init(fills: [FuelFillRecord], services: [ServiceLogRecord], now: Date, calendar: Calendar = .current) {
        let costs = fills.compactMap { fill in fill.totalCost.map { (date: fill.date, amount: $0, isFuel: true) } }
            + services.compactMap { service in service.totalCost.map { (date: service.date, amount: $0, isFuel: false) } }
        fuelTotal = costs.filter(\.isFuel).reduce(0) { $0 + $1.amount }
        serviceTotal = costs.filter { !$0.isFuel }.reduce(0) { $0 + $1.amount }
        hasData = !costs.isEmpty

        let year = calendar.component(.year, from: now)
        thisYear = costs.filter { calendar.component(.year, from: $0.date) == year && $0.date <= now }.reduce(0) { $0 + $1.amount }
        let start = calendar.date(byAdding: .month, value: -12, to: now) ?? now
        lastTwelveMonths = costs.filter { $0.date > start && $0.date <= now }.reduce(0) { $0 + $1.amount }

        let odometers = fills.map(\.odometerKm) + services.map(\.odometerKm)
        if let low = odometers.min(), let high = odometers.max(), high - low > 0, hasData {
            costPerKm = (fuelTotal + serviceTotal) / (high - low)
        } else {
            costPerKm = nil
        }
    }
}
