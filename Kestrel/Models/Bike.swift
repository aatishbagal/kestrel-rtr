import BikeKit
import Foundation
import SwiftData

@Model
final class Bike {
    static let defaultDisplayName = "RTR 200 4V"

    var peripheralIdentifier: String?
    var displayName: String = Bike.defaultDisplayName
    @Attribute(.externalStorage) var photo: Data?

    init(peripheralIdentifier: String? = nil, displayName: String = Bike.defaultDisplayName, photo: Data? = nil) {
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

nonisolated extension [Bike] {
    var displayName: String {
        map(\.displayName).compactMap(BikeName.cleaned).first { $0 != Bike.defaultDisplayName } ?? Bike.defaultDisplayName
    }
}
