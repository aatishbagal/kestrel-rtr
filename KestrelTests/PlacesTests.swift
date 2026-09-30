import BikeKit
import Foundation
import SwiftData
import Testing
@testable import Kestrel

private final class FakeBikeService: BikeService {
    var status = BikeStatus.disconnected

    func statusUpdates() -> AsyncStream<BikeStatus> {
        AsyncStream { $0.finish() }
    }

    func start() {}
    func stop() {}
}

private final class FakeLocationProvider: LocationProvider {
    var fix: LocationFix?

    func requestAuthorization() {}
    func setUpdating(_ isUpdating: Bool) {}

    func locationUpdates() -> AsyncStream<LocationFix> {
        AsyncStream { $0.finish() }
    }

    func currentLocation() async -> LocationFix? {
        fix
    }

    func move(to latitude: Double, _ longitude: Double) {
        fix = LocationFix(timestamp: .now, latitude: latitude, longitude: longitude, horizontalAccuracy: 5)
    }
}

private final class FakeGeocoder: PlaceGeocoder {
    var name: String?
    private(set) var lookups = 0

    func placeName(latitude: Double, longitude: Double) async -> String? {
        lookups += 1
        return name
    }
}

private struct Harness {
    let context: ModelContext
    let location = FakeLocationProvider()
    let geocoder = FakeGeocoder()
    let service: ParkedLocationService

    init() throws {
        context = ModelContext(try ModelContainer.kestrelInMemory())
        service = ParkedLocationService(bikeService: FakeBikeService(), locationProvider: location, geocoder: geocoder, modelContext: context)
    }

    func places(_ kind: Place.Kind) throws -> [Place] {
        try context.fetch(FetchDescriptor<Place>()).filter { $0.kind == kind }
    }
}

@Suite struct ParkedLocationServiceTests {
    @Test func savesTheParkedSpotWithItsGeocodedName() async throws {
        let harness = try Harness()
        harness.location.move(to: 18.4655, 73.8577)
        harness.geocoder.name = "Balaji Nagar"

        let parked = try #require(await harness.service.saveParkedLocation())
        #expect(parked.kind == .parked)
        #expect(parked.name == "Balaji Nagar")
        #expect(parked.latitude == 18.4655)
        #expect(parked.longitude == 73.8577)
    }

    @Test func keepsOnlyOneParkedPlaceAcrossDisconnects() async throws {
        let harness = try Harness()
        harness.context.insert(Place(kind: .pinned, name: "Home", latitude: 18.5074, longitude: 73.8077))
        try harness.context.save()

        harness.location.move(to: 18.4655, 73.8577)
        harness.geocoder.name = "Balaji Nagar"
        await harness.service.saveParkedLocation(at: .now.addingTimeInterval(-600))
        harness.location.move(to: 18.5204, 73.8567)
        harness.geocoder.name = "Shivajinagar"
        await harness.service.saveParkedLocation()

        let parked = try harness.places(.parked)
        #expect(parked.map(\.name) == ["Shivajinagar"])
        #expect(try harness.places(.pinned).map(\.name) == ["Home"])
    }

    @Test func reparkingAtTheSameSpotKeepsTheNameWithoutGeocoding() async throws {
        let harness = try Harness()
        harness.location.move(to: 18.4655, 73.8577)
        harness.geocoder.name = "Balaji Nagar"
        await harness.service.saveParkedLocation(at: .now.addingTimeInterval(-600))
        harness.location.move(to: 18.4656, 73.8577)
        harness.geocoder.name = "Somewhere else"
        let later = Date.now
        await harness.service.saveParkedLocation(at: later)

        let parked = try harness.places(.parked)
        #expect(parked.map(\.name) == ["Balaji Nagar"])
        #expect(parked.first?.createdAt == later)
        #expect(harness.geocoder.lookups == 1)
    }

    @Test func fallsBackToCoordinatesWhenGeocodingFails() async throws {
        let harness = try Harness()
        harness.location.move(to: 18.4655, 73.8577)

        let parked = try #require(await harness.service.saveParkedLocation())
        #expect(parked.name == "18.4655, 73.8577")
    }

    @Test func savesNothingWithoutALocation() async throws {
        let harness = try Harness()
        #expect(await harness.service.saveParkedLocation() == nil)
        #expect(try harness.places(.parked).isEmpty)
    }

    @Test func pinsAppendAfterExistingPins() async throws {
        let harness = try Harness()
        harness.location.move(to: 18.5074, 73.8077)
        harness.geocoder.name = "Kothrud"
        let first = try #require(await harness.service.pinCurrentLocation())
        harness.geocoder.name = "Hinjewadi"
        let second = try #require(await harness.service.pin(latitude: 18.5913, longitude: 73.7389))

        #expect(first.kind == .pinned)
        #expect(first.name == "Kothrud")
        #expect(second.name == "Hinjewadi")
        #expect(second.sortOrder > first.sortOrder)
        #expect(try Place.pinnedPlaces(in: harness.context).map(\.name) == ["Kothrud", "Hinjewadi"])
    }
}

@Suite struct PinnedOrderTests {
    private func pinned(_ names: [String], in context: ModelContext) throws -> [Place] {
        for name in names {
            try Place.addPinned(name: name, latitude: 18.5, longitude: 73.8, in: context)
        }
        return try Place.pinnedPlaces(in: context)
    }

    @Test func movingARowDownRewritesSortOrder() throws {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        let places = try pinned(["Home", "Work", "Gym", "Cafe"], in: context)

        try Place.movePinned(places, fromOffsets: IndexSet(integer: 0), toOffset: 3, in: context)

        let reordered = try Place.pinnedPlaces(in: context)
        #expect(reordered.map(\.name) == ["Work", "Gym", "Home", "Cafe"])
        #expect(reordered.map(\.sortOrder) == [0, 1, 2, 3])
    }

    @Test func movingARowUpRewritesSortOrder() throws {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        let places = try pinned(["Home", "Work", "Gym"], in: context)

        try Place.movePinned(places, fromOffsets: IndexSet(integer: 2), toOffset: 0, in: context)

        #expect(try Place.pinnedPlaces(in: context).map(\.name) == ["Gym", "Home", "Work"])
    }

    @Test func newPinsGoAfterAReorderedList() throws {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        let places = try pinned(["Home", "Work"], in: context)
        try Place.movePinned(places, fromOffsets: IndexSet(integer: 1), toOffset: 0, in: context)

        try Place.addPinned(name: "Gym", latitude: 18.5, longitude: 73.8, in: context)

        #expect(try Place.pinnedPlaces(in: context).map(\.name) == ["Work", "Home", "Gym"])
    }
}

@Suite struct PlaceNamingTests {
    @Test func picksTheNeighbourhoodOverHouseNumbersAndTheCity() {
        #expect(PlaceNaming.name(shortAddress: "30/24, Nityanand Society, Dhankawadi, Pune", itemName: "30/24, Nityanand Society", cityName: "Pune") == "Dhankawadi")
        #expect(PlaceNaming.name(shortAddress: "Late Nanasaheb Sutar Road, Alkapuri Society, Kothrud, Pune", itemName: nil, cityName: "Pune") == "Kothrud")
    }

    @Test func fallsBackToTheItemNameAndThenTheCity() {
        #expect(PlaceNaming.name(shortAddress: "1 Apple Park Way, Cupertino", itemName: "Apple Park", cityName: "Cupertino") == "Apple Park")
        #expect(PlaceNaming.name(shortAddress: nil, itemName: nil, cityName: "Pune") == "Pune")
        #expect(PlaceNaming.name(shortAddress: nil, itemName: " ", cityName: nil) == nil)
    }
}
