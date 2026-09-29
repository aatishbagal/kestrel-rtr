import Foundation
import SwiftData

@Model
final class Place {
    enum Kind: String, Codable, CaseIterable {
        case parked
        case pinned
    }

    var id: UUID = UUID()
    var rawKind: String = Kind.pinned.rawValue
    var name: String = ""
    var latitude: Double = 0
    var longitude: Double = 0
    var createdAt: Date = Date.now
    var sortOrder: Int = 0

    init(
        id: UUID = UUID(),
        kind: Kind,
        name: String,
        latitude: Double,
        longitude: Double,
        createdAt: Date = .now,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.rawKind = kind.rawValue
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.createdAt = createdAt
        self.sortOrder = sortOrder
    }

    var kind: Kind {
        get { Kind(rawValue: rawKind) ?? .pinned }
        set { rawKind = newValue.rawValue }
    }
}

extension Place {
    static func parkedPlaces(in context: ModelContext) throws -> [Place] {
        let parked = Kind.parked.rawValue
        let descriptor = FetchDescriptor<Place>(
            predicate: #Predicate { $0.rawKind == parked },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    static func currentParked(in context: ModelContext) throws -> Place? {
        try parkedPlaces(in: context).first
    }

    @discardableResult
    static func setParked(
        name: String,
        latitude: Double,
        longitude: Double,
        at date: Date = .now,
        in context: ModelContext
    ) throws -> Place {
        for place in try parkedPlaces(in: context) {
            context.delete(place)
        }
        let place = Place(kind: .parked, name: name, latitude: latitude, longitude: longitude, createdAt: date)
        context.insert(place)
        try context.save()
        return place
    }
}
