import BikeKit
import Foundation
import NavKit
import RideActivity
import SwiftData
import Testing
@testable import Kestrel

private let start = Date(timeIntervalSince1970: 1_790_640_000)
private let metresPerDegreeLatitude = 111_000.0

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
}

private final class FakeGeocoder: PlaceGeocoder {
    func placeName(latitude: Double, longitude: Double) async -> String? {
        "Invented address"
    }
}

// Invented coordinates over open water.
private final class Harness {
    let context: ModelContext
    let location = FakeLocationProvider()
    let rides: RideRecordingService
    let handler: WidgetActionHandler
    var isLocationDenied = false
    var walkedTo: [String] = []
    var bike: LastKnownBike?
    var reloads: [[WidgetSurface]] = []
    let store = WidgetSnapshotStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
    private(set) var now = start
    private var latitude = 0.5

    init() throws {
        context = ModelContext(try ModelContainer.kestrelInMemory())
        let bikeService = FakeBikeService()
        rides = RideRecordingService(
            bikeService: bikeService,
            locationProvider: location,
            modelContext: context,
            detectsRidesAutomatically: { true }
        )
        var harness: Harness?
        handler = WidgetActionHandler(
            rideRecording: rides,
            places: ParkedLocationService(bikeService: bikeService, locationProvider: location, geocoder: FakeGeocoder(), modelContext: context),
            modelContext: context,
            isLocationDenied: { harness?.isLocationDenied ?? false },
            openWalking: { harness?.walkedTo.append($0.name) }
        )
        harness = self
    }

    func snapshots() -> WidgetSnapshotService {
        WidgetSnapshotService(store: store, modelContext: context, rideRecording: rides, bike: { self.bike }, reload: { self.reloads.append($0) })
    }

    func ride(seconds: Int, kmh: Double, connected: Bool = true) {
        for _ in 0..<seconds {
            now = now.addingTimeInterval(1)
            rides.apply(connected ? BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: Int(kmh), rpm: 3000, gear: .engaged(3))) : .disconnected)
            latitude += kmh / 3.6 / metresPerDegreeLatitude
            rides.apply(LocationFix(timestamp: now, latitude: latitude, longitude: -30.5, speedKmh: kmh, course: 0, horizontalAccuracy: 5))
            rides.tick(at: now)
        }
    }

    func savedRides() throws -> [Ride] {
        try context.fetch(FetchDescriptor<Ride>())
    }
}

@Suite struct WidgetSortieTests {
    @Test func startsASortieWhenNothingIsRecording() throws {
        let harness = try Harness()
        try harness.handler.startSortie()
        #expect(harness.rides.activeRide?.kind == .sortie)
    }

    @Test func convertsAnAutoRideIntoOneContinuousSortie() throws {
        let harness = try Harness()
        harness.ride(seconds: 60, kmh: 36)
        let auto = try #require(harness.rides.activeRide)
        #expect(auto.kind == .auto)
        var events = 0
        harness.rides.onRideEvent = { _ in events += 1 }

        try harness.handler.startSortie()
        let sortie = try #require(harness.rides.activeRide)
        #expect(sortie.kind == .sortie)
        #expect(sortie.id == auto.id)
        #expect(sortie.startedAt == auto.startedAt)
        #expect(sortie.distanceMetres == auto.distanceMetres)
        // No end and no second start, so the Live Activity carries on.
        #expect(events == 0)

        harness.ride(seconds: 30, kmh: 36)
        // An auto ride would end after two minutes without the bike; the sortie waits for the rider.
        harness.ride(seconds: 200, kmh: 36, connected: false)
        #expect(harness.rides.activeRide?.id == auto.id)
        harness.rides.endRideOutsideTheApp(at: harness.now)
        let saved = try #require(try harness.savedRides().first)
        #expect(try harness.savedRides().count == 1)
        #expect(saved.kind == .sortie)
        #expect(saved.startDate == auto.startedAt)
        #expect(saved.distance > auto.distanceMetres)
    }

    @Test func startingDuringASortieChangesNothing() throws {
        let harness = try Harness()
        try harness.handler.startSortie()
        let id = harness.rides.activeRide?.id
        try harness.handler.startSortie()
        #expect(harness.rides.activeRide?.id == id)
    }

    @Test func withoutLocationAccessOnlyARunningRideCanBecomeASortie() throws {
        let harness = try Harness()
        harness.isLocationDenied = true
        #expect(throws: WidgetActionError.locationDenied) { try harness.handler.startSortie() }
        #expect(harness.rides.activeRide == nil)
        harness.ride(seconds: 60, kmh: 36)
        try harness.handler.startSortie()
        #expect(harness.rides.activeRide?.kind == .sortie)
    }

    @Test func aShortSortieEndedOutsideTheAppWaitsForTheRider() throws {
        let harness = try Harness()
        try harness.handler.startSortie()
        harness.handler.endRide()
        #expect(harness.rides.activeRide == nil)
        #expect(harness.rides.pendingShortRide?.reason == .rider)
        #expect(try harness.savedRides().isEmpty)
        harness.rides.resolvePendingShortRide(saving: true)
        #expect(try harness.savedRides().count == 1)
    }

    @Test func widgetLinksDoWhatTheButtonsDo() throws {
        let harness = try Harness()
        harness.handler.open(.startSortie)
        #expect(harness.rides.activeRide?.kind == .sortie)
        harness.handler.open(.endSortie)
        #expect(harness.rides.activeRide == nil)
        harness.handler.open(.walkToBike)
        #expect(harness.handler.request == .places)

        harness.isLocationDenied = true
        harness.handler.open(.startSortie)
        #expect(harness.rides.activeRide == nil)
        #expect(harness.handler.request == .locationProblem)
    }

    @Test func endingWithoutARideDoesNothing() throws {
        let harness = try Harness()
        harness.handler.endRide()
        #expect(harness.rides.pendingShortRide == nil)
    }
}

@Suite struct WidgetDestinationTests {
    @Test func walksToTheParkedBikeAndOpensThePlacesWithoutOne() throws {
        let harness = try Harness()
        harness.handler.openWalkingDirections()
        #expect(harness.handler.request == .places)
        harness.handler.request = nil
        try Place.setParked(name: "Invented Pier", latitude: 0.5, longitude: -30.5, in: harness.context)
        harness.handler.openWalkingDirections()
        #expect(harness.walkedTo == ["Invented Pier"])
        #expect(harness.handler.request == nil)
    }

    @Test func offersNoWalkWhileRiding() throws {
        let harness = try Harness()
        try Place.setParked(name: "Invented Pier", latitude: 0.5, longitude: -30.5, in: harness.context)
        try harness.handler.startSortie()
        harness.handler.openWalkingDirections()
        #expect(harness.walkedTo.isEmpty)
    }

    @Test func handsAPinToTheRoutePreviewAndOpensThePlacesForADeletedOne() throws {
        let harness = try Harness()
        let pin = try Place.addPinned(name: "Buoy", latitude: 0.6, longitude: -30.6, in: harness.context)
        harness.handler.openNavigation(to: pin.id)
        #expect(harness.handler.request == .navigate(pin.destination))
        harness.handler.openNavigation(to: UUID())
        #expect(harness.handler.request == .places)
    }

    @Test func pinsWithANeutralNameAndFailsClearlyWithoutALocation() async throws {
        let harness = try Harness()
        await #expect(throws: WidgetActionError.locationUnavailable) { try await harness.handler.pinCurrentLocation() }
        harness.location.fix = LocationFix(timestamp: start, latitude: 0.7, longitude: -30.7, horizontalAccuracy: 5)
        #expect(try await harness.handler.pinCurrentLocation() == NavigateView.droppedPinName)
        #expect(try Place.pinnedPlaces(in: harness.context).map(\.name) == [NavigateView.droppedPinName])
        harness.isLocationDenied = true
        await #expect(throws: WidgetActionError.locationDenied) { try await harness.handler.pinCurrentLocation() }
    }

    @Test func thePlaceQueryReadsThePinsFromTheSnapshot() async throws {
        let harness = try Harness()
        let pin = try Place.addPinned(name: "Buoy", latitude: 0.6, longitude: -30.6, in: harness.context)
        var query = PlaceQuery()
        query.store = harness.store
        #expect(try await query.suggestedEntities().isEmpty)
        harness.snapshots().refresh(at: start)
        #expect(try await query.suggestedEntities().map(\.name) == ["Buoy"])
        #expect(try await query.entities(for: [UUID(), pin.id]).map(\.id) == [pin.id])
    }
}

@Suite struct WidgetSnapshotServiceTests {
    @Test func writesWhatTheWidgetsShow() throws {
        let harness = try Harness()
        try Place.setParked(name: "Invented Pier", latitude: 0.5, longitude: -30.5, in: harness.context)
        harness.bike = LastKnownBike(odometerKm: 12_480.4, fuelBars: 6, fuelReadAt: start, seenAt: start)
        let monday = WidgetSnapshot.Week.start(containing: start)
        harness.context.insert(Ride(kind: .auto, startDate: monday.addingTimeInterval(60), endDate: monday.addingTimeInterval(120), distance: 4_000))
        harness.context.insert(Ride(kind: .auto, startDate: monday.addingTimeInterval(-60), endDate: monday, distance: 9_000))
        try harness.context.save()
        harness.snapshots().refresh(at: start)

        let snapshot = try #require(harness.store.load())
        #expect(snapshot.parked?.name == "Invented Pier")
        #expect(snapshot.fuelBars == 6)
        #expect(snapshot.odometerKm == 12_480)
        #expect(snapshot.recording == .idle)
        #expect(snapshot.week == .init(start: monday, distance: 4_000, rideCount: 1))
        #expect(harness.reloads.count == 1)
    }

    @Test func holdsAChangeBackForThirtySecondsAndReloadsOnlyTheAffectedSurfaces() throws {
        let harness = try Harness()
        let service = harness.snapshots()
        service.refresh(at: start)
        harness.rides.startSortie(at: start)
        service.refresh(at: start + 10)
        #expect(harness.store.load()?.recording == .idle)
        service.refresh(at: start + 31)
        #expect(harness.store.load()?.recording == .sortie)
        service.refresh(at: start + 100)
        #expect(harness.reloads.count == 2)
        #expect(harness.reloads.last?.contains(.sortieControl) == true)
        #expect(harness.reloads.last?.contains(.goHomeControl) == false)
    }

    @Test func aThemeChangeIsWrittenAtOnceAndReloadsTheHomeWidget() throws {
        let harness = try Harness()
        var theme = Theme.red
        let service = WidgetSnapshotService(
            store: harness.store, modelContext: harness.context, rideRecording: harness.rides,
            bike: { nil }, theme: { theme }, reload: { harness.reloads.append($0) }
        )
        service.refresh(at: start)
        theme = .slate
        service.themeChanged(at: start.addingTimeInterval(1))
        #expect(harness.store.load()?.theme == .slate)
        #expect(harness.reloads.last == [.home])
    }

    @Test func clearingTheParkedSpotClearsItFromTheSnapshot() throws {
        let harness = try Harness()
        let place = try Place.setParked(name: "Invented Pier", latitude: 0.5, longitude: -30.5, in: harness.context)
        let service = harness.snapshots()
        service.refresh(at: start)
        harness.context.delete(place)
        try harness.context.save()
        service.refresh(at: start + 31)
        let snapshot = try #require(harness.store.load())
        #expect(snapshot.parked == nil)
    }
}
