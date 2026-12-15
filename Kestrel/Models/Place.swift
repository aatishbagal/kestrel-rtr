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
    // The bike this belongs to. Nil means the first bike.
    var bikeID: UUID?

    init(
        id: UUID = UUID(),
        kind: Kind,
        name: String,
        latitude: Double,
        longitude: Double,
        createdAt: Date = .now,
        sortOrder: Int = 0,
        bikeID: UUID? = nil
    ) {
        self.id = id
        self.rawKind = kind.rawValue
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.createdAt = createdAt
        self.sortOrder = sortOrder
        self.bikeID = bikeID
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
        let place = Place(kind: .parked, name: name, latitude: latitude, longitude: longitude, createdAt: date, bikeID: Bike.activeID(in: context))
        context.insert(place)
        try context.save()
        return place
    }
}

extension Place {
    static func pinnedPlaces(in context: ModelContext) throws -> [Place] {
        let pinned = Kind.pinned.rawValue
        let descriptor = FetchDescriptor<Place>(
            predicate: #Predicate { $0.rawKind == pinned },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        return try context.fetch(descriptor)
    }

    @discardableResult
    static func addPinned(
        name: String,
        latitude: Double,
        longitude: Double,
        at date: Date = .now,
        in context: ModelContext
    ) throws -> Place {
        let nextOrder = (try pinnedPlaces(in: context).map(\.sortOrder).max() ?? -1) + 1
        let place = Place(kind: .pinned, name: name, latitude: latitude, longitude: longitude, createdAt: date, sortOrder: nextOrder, bikeID: Bike.activeID(in: context))
        context.insert(place)
        try context.save()
        return place
    }

    static func movePinned(_ pinned: [Place], fromOffsets source: IndexSet, toOffset destination: Int, in context: ModelContext) throws {
        var ordered = pinned.indices.filter { !source.contains($0) }.map { pinned[$0] }
        let insertionIndex = destination - source.count { $0 < destination }
        ordered.insert(contentsOf: source.map { pinned[$0] }, at: insertionIndex)
        for (index, place) in ordered.enumerated() where place.sortOrder != index {
            place.sortOrder = index
        }
        try context.save()
    }
}
