import FuelKit
import Foundation
import SwiftData

// One service entry: one or more services done together, with one shared total cost. Kept in the same store as
// the fill-ups and synced to the rider's private iCloud. Every property has a default or is optional and nothing
// is unique, as CloudKit requires.
@Model
final class ServiceRecord {
    var id: UUID = UUID()
    var date: Date = Date.now
    var odometerKm: Double = 0
    // Nil when the cost was not entered.
    var totalCost: Double?
    // The names, one per line, in one plain text value so CloudKit stores an ordinary string field.
    var serviceNamesText: String = ""
    var notes: String?
    var createdAt: Date = Date.now
    // Set on entries brought in by one CSV import, so that import can be undone. Nil when typed in Kestrel.
    var importBatchID: UUID?
    // The bike this belongs to. Nil means the first bike.
    var bikeID: UUID?

    init(
        id: UUID = UUID(),
        date: Date = .now,
        odometerKm: Double = 0,
        totalCost: Double? = nil,
        serviceNames: [String] = [],
        notes: String? = nil,
        createdAt: Date = .now,
        importBatchID: UUID? = nil,
        bikeID: UUID? = nil
    ) {
        self.id = id
        self.date = date
        self.odometerKm = odometerKm
        self.totalCost = totalCost
        serviceNamesText = Self.text(serviceNames)
        self.notes = notes
        self.createdAt = createdAt
        self.importBatchID = importBatchID
        self.bikeID = bikeID
    }

    var serviceNames: [String] {
        get { serviceNamesText.split(separator: "\n").map(String.init) }
        set { serviceNamesText = Self.text(newValue) }
    }

    var record: ServiceLogRecord {
        ServiceLogRecord(
            id: id,
            date: date,
            createdAt: createdAt,
            odometerKm: odometerKm,
            totalCost: totalCost,
            serviceNames: serviceNames,
            notes: notes
        )
    }

    private static func text(_ names: [String]) -> String {
        names.map(ServiceNames.tidy).filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

// How often one service is due, set by the rider. Kestrel supplies no values: the manufacturer's schedule is not
// known to it.
@Model
final class ServiceIntervalSetting {
    var serviceName: String = ""
    var everyKm: Int?
    var everyMonths: Int?
    // The bike this belongs to. Nil means the first bike.
    var bikeID: UUID?

    init(serviceName: String = "", everyKm: Int? = nil, everyMonths: Int? = nil, bikeID: UUID? = nil) {
        self.serviceName = serviceName
        self.everyKm = everyKm
        self.everyMonths = everyMonths
        self.bikeID = bikeID
    }

    var interval: ServiceInterval {
        ServiceInterval(serviceName: serviceName, everyKm: everyKm, everyMonths: everyMonths)
    }
}
