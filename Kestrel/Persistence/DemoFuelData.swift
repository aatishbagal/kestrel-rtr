import Foundation
import SwiftData

// Fake fill-ups for demo mode and previews. They live in an in-memory store of their own, so they never
// reach the rider's log or iCloud, and anything changed there is gone when Kestrel quits.
enum DemoFuelData {
    static let fallbackOdometerKm = 5_000.0

    // Oldest first: how far was ridden since the fill-up before, the litres added and whether it filled up.
    private static let history: [(distanceKm: Double, litres: Double, isFullTank: Bool)] = [
        (0, 10, true),
        (400, 10, true),
        (380, 10, true),
        (200, 4, false),
        (220, 6, true),
        (400, 10, true),
        (440, 10, true),
    ]
    private static let pricePerLitre = 100.0
    private static let daysBetweenFills = 10.0

    private static var cached: (container: ModelContainer, followsDemoBike: Bool)?

    // The history ends a little behind the demo bike's odometer, so the range has a distance. The demo bike
    // picks a new odometer each launch, so a store built before it connected is rebuilt once it reports one.
    static func container(liveOdometerKm: Double?, storedOdometerKm: Double?) -> ModelContainer? {
        if let cached, cached.followsDemoBike || liveOdometerKm == nil { return cached.container }
        guard let container = makeContainer(odometerKm: liveOdometerKm ?? storedOdometerKm ?? fallbackOdometerKm) else { return nil }
        cached = (container, liveOdometerKm != nil)
        return container
    }

    static func makeContainer(fillCount: Int? = nil, odometerKm: Double = fallbackOdometerKm, now: Date = .now) -> ModelContainer? {
        guard let container = try? ModelContainer.kestrelInMemory() else { return nil }
        let context = container.mainContext
        let fills = fills(endingBefore: odometerKm, now: now)
        for fill in fills.suffix(fillCount ?? fills.count) {
            context.insert(fill)
        }
        for ride in rides(between: fills) {
            context.insert(ride)
        }
        try? context.save()
        return container
    }

    static func fills(endingBefore odometerKm: Double, now: Date) -> [FuelFill] {
        let total = history.reduce(0) { $0 + $1.distanceKm }
        let lastOdometer = max(((odometerKm - 100) / 100).rounded(.down) * 100, total + 100)
        var odometer = lastOdometer - total
        return history.enumerated().map { index, entry in
            odometer += entry.distanceKm
            let age = Double(history.count - 1 - index) * daysBetweenFills + 3
            let date = now.addingTimeInterval(-age * 86_400)
            return FuelFill(
                date: date,
                litres: entry.litres,
                totalCost: entry.litres * pricePerLitre,
                odometerKm: odometer,
                isFullTank: entry.isFullTank,
                brand: "Demo fuel",
                notes: "Demo data",
                createdAt: date
            )
        }
    }

    // One ride after each fill-up but the last, for the average speed per tank.
    private static func rides(between fills: [FuelFill]) -> [Ride] {
        fills.dropLast().enumerated().map { index, fill in
            let start = fill.date.addingTimeInterval(86_400)
            let kilometres = Double(30 + index * 5)
            return Ride(
                kind: .auto,
                startDate: start,
                endDate: start.addingTimeInterval(3_600),
                distance: kilometres * 1000,
                duration: 3_600,
                averageSpeed: kilometres
            )
        }
    }
}
