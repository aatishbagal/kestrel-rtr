import Foundation

// One fill-up as the calculations and exports see it, with no storage attached.
public struct FuelFillRecord: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    public var createdAt: Date
    public var litres: Double
    // The stored money value; the price per litre is derived from it. Nil when the cost was not entered.
    public var totalCost: Double?
    public var odometerKm: Double
    public var isFullTank: Bool
    // A fill-up before this one was not logged, so the distance up to here cannot be measured.
    public var missedPreviousFill: Bool
    public var brand: String?
    public var notes: String?

    public init(
        id: UUID = UUID(),
        date: Date,
        createdAt: Date? = nil,
        litres: Double,
        totalCost: Double? = nil,
        odometerKm: Double,
        isFullTank: Bool = true,
        missedPreviousFill: Bool = false,
        brand: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.date = date
        self.createdAt = createdAt ?? date
        self.litres = litres
        self.totalCost = totalCost
        self.odometerKm = odometerKm
        self.isFullTank = isFullTank
        self.missedPreviousFill = missedPreviousFill
        self.brand = brand
        self.notes = notes
    }

    public var pricePerLitre: Double? {
        guard let totalCost, litres > 0 else { return nil }
        return totalCost / litres
    }
}

// A recorded ride, reduced to what fuel calculations use.
public struct FuelRide: Hashable, Sendable {
    public var startDate: Date
    public var distanceKm: Double
    public var movingSeconds: TimeInterval

    public init(startDate: Date, distanceKm: Double, movingSeconds: TimeInterval) {
        self.startDate = startDate
        self.distanceKm = distanceKm
        self.movingSeconds = movingSeconds
    }
}

// An odometer value from the bike and when it was read.
public struct OdometerReading: Hashable, Sendable {
    public var km: Double
    public var readAt: Date

    public init(km: Double, readAt: Date) {
        self.km = km
        self.readAt = readAt
    }
}

extension Sequence where Element == FuelFillRecord {
    // Oldest first. Fill-ups with the same date keep the order they were added in.
    public func chronological() -> [FuelFillRecord] {
        sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }
    }
}
