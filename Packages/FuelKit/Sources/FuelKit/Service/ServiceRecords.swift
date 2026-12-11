import Foundation

// One service entry as the calculations and exports see it, with no storage attached. Several services done
// together share one entry and one total cost.
public struct ServiceLogRecord: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    public var createdAt: Date
    public var odometerKm: Double
    // Nil when the cost was not entered.
    public var totalCost: Double?
    // One or more names, presets and the rider's own, in the order they were chosen.
    public var serviceNames: [String]
    public var notes: String?

    public init(
        id: UUID = UUID(),
        date: Date,
        createdAt: Date? = nil,
        odometerKm: Double,
        totalCost: Double? = nil,
        serviceNames: [String],
        notes: String? = nil
    ) {
        self.id = id
        self.date = date
        self.createdAt = createdAt ?? date
        self.odometerKm = odometerKm
        self.totalCost = totalCost
        self.serviceNames = serviceNames
        self.notes = notes
    }

    public func includes(_ name: String) -> Bool {
        serviceNames.contains { ServiceNames.matches($0, name) }
    }
}

// How often one service is due. Either part may be left empty; Kestrel supplies no values of its own.
public struct ServiceInterval: Hashable, Sendable {
    public var serviceName: String
    public var everyKm: Int?
    public var everyMonths: Int?

    public init(serviceName: String, everyKm: Int? = nil, everyMonths: Int? = nil) {
        self.serviceName = serviceName
        self.everyKm = everyKm
        self.everyMonths = everyMonths
    }

    public var isSet: Bool {
        (everyKm ?? 0) > 0 || (everyMonths ?? 0) > 0
    }
}

extension Sequence where Element == ServiceLogRecord {
    // Oldest first. Entries with the same date keep the order they were added in.
    public func chronological() -> [ServiceLogRecord] {
        sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }
    }
}
