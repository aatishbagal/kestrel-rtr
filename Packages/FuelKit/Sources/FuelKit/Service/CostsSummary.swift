import Foundation

// Money spent on fuel, service and documents, over every record with a cost.
public struct CostsSummary: Hashable, Sendable {
    public var fuelTotal: Double
    public var serviceTotal: Double
    public var documentsTotal: Double
    public var thisYear: Double
    public var lastTwelveMonths: Double
    // The total over the odometer span of all records, fill-ups and service alike. Nil when the span is zero
    // or negative, or nothing has a cost.
    public var costPerKm: Double?
    // False when no record has a cost, so there is nothing to show.
    public var hasData: Bool

    public var total: Double {
        fuelTotal + serviceTotal + documentsTotal
    }

    // Shares of the total, 0 to 1. Nil while the total is zero.
    public var fuelShare: Double? {
        total > 0 ? fuelTotal / total : nil
    }

    public var serviceShare: Double? {
        total > 0 ? serviceTotal / total : nil
    }

    public var documentsShare: Double? {
        total > 0 ? documentsTotal / total : nil
    }

    private enum Category {
        case fuel
        case service
        case document
    }

    public init(
        fills: [FuelFillRecord],
        services: [ServiceLogRecord],
        documents: [DocumentRecord] = [],
        now: Date,
        calendar: Calendar = .current
    ) {
        var costs: [(date: Date, amount: Double, category: Category)] = []
        costs += fills.compactMap { fill in fill.totalCost.map { (fill.date, $0, .fuel) } }
        costs += services.compactMap { service in service.totalCost.map { (service.date, $0, .service) } }
        costs += documents.compactMap { document in document.cost.map { (document.costDate, $0, .document) } }
        func total(_ category: Category) -> Double {
            costs.filter { $0.category == category }.reduce(0) { $0 + $1.amount }
        }
        fuelTotal = total(.fuel)
        serviceTotal = total(.service)
        documentsTotal = total(.document)
        hasData = !costs.isEmpty

        let year = calendar.component(.year, from: now)
        thisYear = costs.filter { calendar.component(.year, from: $0.date) == year && $0.date <= now }.reduce(0) { $0 + $1.amount }
        let start = calendar.date(byAdding: .month, value: -12, to: now) ?? now
        lastTwelveMonths = costs.filter { $0.date > start && $0.date <= now }.reduce(0) { $0 + $1.amount }

        let odometers = fills.map(\.odometerKm) + services.map(\.odometerKm)
        if let low = odometers.min(), let high = odometers.max(), high - low > 0, hasData {
            costPerKm = (fuelTotal + serviceTotal + documentsTotal) / (high - low)
        } else {
            costPerKm = nil
        }
    }
}
