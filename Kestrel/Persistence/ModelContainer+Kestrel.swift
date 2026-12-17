import Foundation
import SwiftData

extension Schema {
    static let kestrel = Schema([
        Ride.self, Place.self, Bike.self, FuelFill.self, ServiceRecord.self, ServiceIntervalSetting.self,
        BikeDocument.self, DocumentAttachment.self,
    ])
}

extension ModelConfiguration {
    // Syncs to the first iCloud container in Kestrel.entitlements (KESTREL_ICLOUD_CONTAINER in Config/).
    // Builds without the iCloud entitlement, such as CI, keep a local-only store instead of crashing.
    static var kestrel: ModelConfiguration {
        ModelConfiguration(schema: .kestrel, cloudKitDatabase: .automatic)
    }

    static var kestrelInMemory: ModelConfiguration {
        ModelConfiguration(schema: .kestrel, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    }
}

extension ModelContainer {
    static func kestrel() throws -> ModelContainer {
        try ModelContainer(for: .kestrel, configurations: .kestrel)
    }

    static func kestrelInMemory() throws -> ModelContainer {
        try ModelContainer(for: .kestrel, configurations: .kestrelInMemory)
    }
}
