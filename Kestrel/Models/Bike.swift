import BikeKit
import Foundation
import SwiftData

@Model
final class Bike {
    static let defaultDisplayName = "RTR 200 4V"

    // Added in 0.26.0. Optional, so older stores migrate without a value; assignIDs fills it in once.
    var id: UUID?
    var peripheralIdentifier: String?
    var displayName: String = Bike.defaultDisplayName
    @Attribute(.externalStorage) var photo: Data?

    init(id: UUID = UUID(), peripheralIdentifier: String? = nil, displayName: String = Bike.defaultDisplayName, photo: Data? = nil) {
        self.id = id
        self.peripheralIdentifier = peripheralIdentifier
        self.displayName = displayName
        self.photo = photo
    }
}

// Kestrel has one bike. Two records can still appear when a second device syncs through iCloud, so reading
// prefers a name the owner chose and renaming sets every record.
extension Bike {
    static func displayName(in context: ModelContext) -> String {
        let bikes = (try? context.fetch(FetchDescriptor<Bike>())) ?? []
        return bikes.displayName
    }

    // Creates the bike's record the first time; an empty name goes back to the default.
    static func rename(to input: String, in context: ModelContext) throws {
        let name = BikeName.cleaned(input) ?? defaultDisplayName
        let bikes = try context.fetch(FetchDescriptor<Bike>())
        if bikes.isEmpty {
            context.insert(Bike(displayName: name))
        }
        for bike in bikes where bike.displayName != name {
            bike.displayName = name
        }
        try context.save()
    }
}

// Every record that belongs to a bike carries an optional bikeID, ready for more than one bike. Nothing is
// filtered by it yet. Nil, or an id that matches no bike, means the first bike.
extension Bike {
    // Gives the existing record its id, once. Records of the same bike that came from another device share it.
    static func assignIDs(in context: ModelContext) throws {
        let bikes = try context.fetch(FetchDescriptor<Bike>())
        guard bikes.contains(where: { $0.id == nil }) else { return }
        let id = bikes.activeID ?? UUID()
        for bike in bikes where bike.id == nil {
            bike.id = id
        }
        try context.save()
    }

    // The id new records get. Nil while there is no Bike record, which is created when the bike is first named.
    nonisolated static func activeID(in context: ModelContext) -> UUID? {
        ((try? context.fetch(FetchDescriptor<Bike>())) ?? []).activeID
    }
}

nonisolated extension [Bike] {
    // The same choice on every device when two records exist.
    var activeID: UUID? {
        compactMap(\.id).min { $0.uuidString < $1.uuidString }
    }

    var displayName: String {
        map(\.displayName).compactMap(BikeName.cleaned).first { $0 != Bike.defaultDisplayName } ?? Bike.defaultDisplayName
    }
}
