import FuelKit
import Foundation
import SwiftData

// One fill-up, kept in the same store as rides and synced to the rider's private iCloud. Every property
// has a default or is optional, as CloudKit requires. No location is stored.
@Model
final class FuelFill {
    var id: UUID = UUID()
    var date: Date = Date.now
    var litres: Double = 0
    // Money is stored as the total paid; the price per litre is derived. Nil when it was not entered.
    var totalCost: Double?
    var odometerKm: Double = 0
    var isFullTank: Bool = true
    var missedPreviousFill: Bool = false
    var brand: String?
    var notes: String?
    var createdAt: Date = Date.now
    // Set on fill-ups brought in by one CSV import, so that import can be undone. Nil when typed in Kestrel.
    var importBatchID: UUID?
    // The bike this belongs to. Nil means the first bike.
    var bikeID: UUID?

    init(
        id: UUID = UUID(),
        date: Date = .now,
        litres: Double = 0,
        totalCost: Double? = nil,
        odometerKm: Double = 0,
        isFullTank: Bool = true,
        missedPreviousFill: Bool = false,
        brand: String? = nil,
        notes: String? = nil,
        createdAt: Date = .now,
        importBatchID: UUID? = nil,
        bikeID: UUID? = nil
    ) {
        self.id = id
        self.date = date
        self.litres = litres
        self.totalCost = totalCost
        self.odometerKm = odometerKm
        self.isFullTank = isFullTank
        self.missedPreviousFill = missedPreviousFill
        self.brand = brand
        self.notes = notes
        self.createdAt = createdAt
        self.importBatchID = importBatchID
        self.bikeID = bikeID
    }

    var record: FuelFillRecord {
        FuelFillRecord(
            id: id,
            date: date,
            createdAt: createdAt,
            litres: litres,
            totalCost: totalCost,
            odometerKm: odometerKm,
            isFullTank: isFullTank,
            missedPreviousFill: missedPreviousFill,
            brand: brand,
            notes: notes
        )
    }
}

extension Ride {
    var fuelRide: FuelRide {
        FuelRide(startDate: startDate, distanceKm: distance / 1000, movingSeconds: duration)
    }
}
