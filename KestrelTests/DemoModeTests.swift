import BikeKit
import Foundation
import FuelKit
import NavKit
import RideActivity
import SwiftData
import SwiftUI
import Testing
@testable import Kestrel

private final class CountingTransport: BikeTransport {
    var onEvent: ((BikeTransportEvent) -> Void)?
    var radioState = BikeRadioState.unknown
    private(set) var activations = 0
    private(set) var radioCalls = 0

    func activate() { activations += 1 }
    func startScan() { radioCalls += 1 }
    func stopScan() {}
    func connect(_ peripheral: UUID) -> Bool {
        radioCalls += 1
        return true
    }
    func retrieve(_ peripheral: UUID) -> Bool {
        radioCalls += 1
        return true
    }
    func cancelConnection(_ peripheral: UUID) {}
    func discoverGATT(_ peripheral: UUID) { radioCalls += 1 }
    func enableNotifications(_ peripheral: UUID, for characteristic: BikeCharacteristicID) { radioCalls += 1 }
    func read(_ peripheral: UUID, _ characteristic: BikeCharacteristicID) { radioCalls += 1 }
    func canSendWriteWithoutResponse(_ peripheral: UUID) -> Bool { true }
    func write(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, type: BikeWriteType, on peripheral: UUID) throws(BikeWriteError) {
        radioCalls += 1
    }
}

private final class CountingActivityHost: ActivityHosting {
    let areActivitiesEnabled = true
    private(set) var starts = 0

    func activities() -> [HostedActivity] { [] }
    func start(_ attributes: RideActivityAttributes, state: RideActivityState) throws(ActivityStartError) -> String {
        starts += 1
        return "activity"
    }
    func update(_ id: String, state: RideActivityState) {}
    func end(_ id: String, state: RideActivityState?, dismissal: ActivityDismissal) {}
}

// The app's session on the real factory, with fakes in place of everything that leaves the process.
private final class Harness {
    let defaults: UserDefaults
    let sharedTheme: UserDefaults
    let demoDefaultsName = "DemoModeTests.demo.\(UUID().uuidString)"
    let container: ModelContainer
    let transport = CountingTransport()
    let activities = CountingActivityHost()
    let watch = FakeWatchSession()
    let notifications = FakeNotificationHost()
    let widgets = WidgetSnapshotStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
    private(set) var realsMade = 0

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "DemoModeTests.\(UUID().uuidString)"))
        sharedTheme = try #require(UserDefaults(suiteName: "DemoModeTests.shared.\(UUID().uuidString)"))
        // The ride recorder would ask iOS for location otherwise, as the app does on its first launch.
        defaults.set(false, forKey: SettingsKeys.detectsRidesAutomatically)
        container = try ModelContainer.kestrelInMemory()
    }

    // A new one stands for a new launch.
    func launch() -> AppSession {
        AppSession(
            demoMode: DemoMode(defaults: defaults),
            makeReal: { [self] in
                realsMade += 1
                return .real(
                    modelContainer: container,
                    defaults: defaults,
                    transport: transport,
                    activityHost: activities,
                    watchHost: watch,
                    notificationHost: notifications,
                    widgetStore: widgets,
                    sharedTheme: sharedTheme
                )
            },
            makeDemo: { [self] in try .demo(copyingLookFrom: defaults, defaultsName: demoDefaultsName) }
        )
    }
}

private func until(_ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

private func rideSortie(on services: AppServices, seconds: Int) {
    let recording = services.rideRecording
    let start = Date.now
    recording.apply(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 60, rpm: 5_000, gear: .engaged(4))))
    recording.startSortie(at: start)
    for second in 1...seconds {
        let position = DemoRoute.position(atDistance: Double(second) * 60 / 3.6)
        let date = start.addingTimeInterval(Double(second))
        recording.apply(LocationFix(timestamp: date, latitude: position.coordinate.latitude, longitude: position.coordinate.longitude, speedKmh: 60, course: 0, horizontalAccuracy: 5))
        recording.tick(at: date)
    }
    recording.endRide(saving: true, at: start.addingTimeInterval(Double(seconds)))
}

@Suite(.serialized) struct DemoModeTests {
    @Test func enteringAndExitingRestoresTheRidersServicesAndStore() async throws {
        let harness = try Harness()
        harness.container.mainContext.insert(Ride(kind: .auto, name: "Before demo", startDate: .now, endDate: .now))
        try harness.container.mainContext.save()
        let session = harness.launch()
        session.start()
        let real = session.services
        await until { harness.transport.activations == 1 }

        session.demoMode.enter()
        #expect(session.services !== real)
        #expect(session.services.isDemo)
        #expect(session.services.bikeService !== real.bikeService)
        #expect(session.services.bikeService.source == .mock)
        #expect(session.services.modelContainer !== real.modelContainer)
        #expect(!real.isRunning)

        session.demoMode.exit()
        #expect(session.services === real)
        #expect(session.services.modelContainer === harness.container)
        #expect(session.services.bikeService.source == .real)
        #expect(real.isRunning)
        #expect(harness.realsMade == 1)
        await until { harness.transport.activations == 2 }
        #expect(harness.transport.activations == 2)
        #expect(RideActivityRegistry.shared.handler === real.outside?.liveActivity)
        #expect(WidgetActionRegistry.shared.handler === real.outside?.widgetActions)
        let rides = try harness.container.mainContext.fetch(FetchDescriptor<Ride>())
        #expect(rides.map(\.name) == ["Before demo"])
        real.suspend()
    }

    @Test func theDemoStoreIsInMemoryAndNeverCloudKit() throws {
        let harness = try Harness()
        let session = harness.launch()
        session.demoMode.enter()
        let configurations = session.services.modelContainer.configurations
        #expect(!configurations.isEmpty)
        #expect(configurations.allSatisfy { $0.isStoredInMemoryOnly && $0.cloudKitContainerIdentifier == nil })
        session.demoMode.exit()
        session.services.suspend()
    }

    @Test func demoWritesNothingOutsideItself() async throws {
        let harness = try Harness()
        let session = harness.launch()
        session.start()
        await until { harness.widgets.load() != nil && harness.watch.activations == 1 }

        session.demoMode.enter()
        let snapshot = harness.widgets.load()
        let watchMessages = harness.watch.sent.count + harness.watch.contexts.count
        let theme = harness.sharedTheme.string(forKey: SharedTheme.key)
        let activations = harness.transport.activations
        let demo = session.services
        rideSortie(on: demo, seconds: 60)
        demo.theme.toggle()
        demo.theme.select(.panchang)
        demo.modelContainer.mainContext.insert(FuelFill(litres: 5, odometerKm: 6_300))
        try demo.modelContainer.mainContext.save()
        session.scenePhaseChanged(to: .background)
        session.scenePhaseChanged(to: .active)
        try await Task.sleep(for: .seconds(1))

        #expect(try demo.modelContainer.mainContext.fetchCount(FetchDescriptor<Ride>()) == DemoData.ridePlans.count + 1)
        let real = harness.container.mainContext
        #expect(try real.fetchCount(FetchDescriptor<Ride>()) == 0)
        #expect(try real.fetchCount(FetchDescriptor<FuelFill>()) == 0)
        #expect(try real.fetchCount(FetchDescriptor<Bike>()) == 0)
        #expect(try real.fetchCount(FetchDescriptor<Place>()) == 0)
        #expect(harness.widgets.load() == snapshot)
        #expect(harness.sharedTheme.string(forKey: SharedTheme.key) == theme)
        #expect(SharedTypeface.load(from: harness.sharedTheme) == .system)
        #expect(harness.watch.sent.count + harness.watch.contexts.count == watchMessages)
        #expect(harness.activities.starts == 0)
        #expect(harness.notifications.posted.isEmpty)
        #expect(harness.notifications.scheduled.isEmpty)
        #expect(harness.transport.activations == activations)
        #expect(harness.transport.radioCalls == 0)
        #expect(RideActivityRegistry.shared.handler == nil)
        #expect(WidgetActionRegistry.shared.handler == nil)
        session.demoMode.exit()
        session.services.suspend()
    }

    @Test func demoHasNothingThatAsksForAPermission() async throws {
        let harness = try Harness()
        harness.defaults.set(true, forKey: SettingsKeys.demoMode)
        let session = harness.launch()
        session.start()
        let demo = session.services
        await until { demo.bikeService.status.connection == .connected }

        #expect(harness.realsMade == 0)
        #expect(demo.outside == nil)
        #expect(harness.transport.activations == 0)
        #expect(harness.notifications.requests == 0)
        #expect(harness.watch.activations == 0)
        // Bluetooth state stays unknown when no central manager is made.
        demo.bikeService.real.start()
        #expect(demo.bikeService.real.radioState == .unknown)
        demo.navigationServices.requestLocationAuthorization()
        #expect(!demo.navigationServices.isLocationDenied())
        let position = try #require(await demo.navigationServices.currentLocation())
        #expect(GeoMath.distance(position, DemoRoute.start) < 1)
        demo.end()
    }

    @Test func theSwitchPersistsButTheDataDoesNot() throws {
        let harness = try Harness()
        let first = harness.launch()
        first.demoMode.enter()
        let context = first.services.modelContainer.mainContext
        context.insert(FuelFill(litres: 5, odometerKm: 6_300))
        try context.save()
        first.services.defaults.set(20.0, forKey: SettingsKeys.fuelTankCapacityLitres)
        first.services.end()

        let second = harness.launch()
        #expect(second.demoMode.isOn)
        #expect(second.services.isDemo)
        #expect(harness.realsMade == 1)
        #expect(second.services.defaults.object(forKey: SettingsKeys.fuelTankCapacityLitres) == nil)
        let fills = try second.services.modelContainer.mainContext.fetch(FetchDescriptor<FuelFill>())
        #expect(!fills.contains { $0.odometerKm == 6_300 })

        second.demoMode.exit()
        #expect(!DemoMode(defaults: harness.defaults).isOn)
        let left = UserDefaults.standard.persistentDomain(forName: harness.demoDefaultsName) ?? [:]
        #expect(left.isEmpty)
        second.services.suspend()
    }

    @Test func aRecordingRideKeepsDemoModeOff() throws {
        let harness = try Harness()
        let session = harness.launch()
        session.services.rideRecording.startSortie()
        #expect(session.demoMode.obstacle() != nil)
        session.demoMode.enter()
        #expect(!session.demoMode.isOn)
        #expect(!session.services.isDemo)
        session.services.rideRecording.endRide(saving: false)
        session.demoMode.enter()
        #expect(session.services.isDemo)
        session.demoMode.exit()
        session.services.suspend()
    }

    @Test func sampleDataThatCannotBeMadeLeavesTheRidersOwn() throws {
        struct Failure: Error {}
        let harness = try Harness()
        harness.defaults.set(true, forKey: SettingsKeys.demoMode)
        let working = harness.launch()
        working.demoMode.exit()
        let real = working.services
        harness.defaults.set(true, forKey: SettingsKeys.demoMode)
        let session = AppSession(demoMode: DemoMode(defaults: harness.defaults), makeReal: { real }, makeDemo: { throw Failure() })
        #expect(session.services === real)
        #expect(!session.demoMode.isOn)
        session.demoMode.enter()
        #expect(session.services === real)
        #expect(!session.demoMode.isOn)
        real.suspend()
    }

    @Test func theEntryCardShowsOnlyWhileNoBikeIsPaired() {
        #expect(TryWithoutBikeCard.isShown(.unpaired, isDemoMode: false))
        #expect(!TryWithoutBikeCard.isShown(.unpaired, isDemoMode: true))
        #expect(!TryWithoutBikeCard.isShown(.waitingForBike, isDemoMode: false))
        #expect(!TryWithoutBikeCard.isShown(nil, isDemoMode: false))
    }
}

@Suite struct DemoDataTests {
    private static let now = Date(timeIntervalSince1970: 1_790_640_000)


    @Test func thereIsEnoughForRangeAndEfficiency() throws {
        let container = try DemoData.makeContainer(now: Self.now)
        let fills = try container.mainContext.fetch(FetchDescriptor<FuelFill>()).map(\.record)
        let rides = try container.mainContext.fetch(FetchDescriptor<Ride>()).map(\.fuelRide)
        let estimate = try #require(FuelRangeEstimate.estimate(
            fills: fills,
            odometer: OdometerReading(km: DemoData.odometerKm, readAt: Self.now),
            rides: rides,
            tankCapacityLitres: FuelPreferences.tankCapacityLitres
        ))
        #expect(estimate.wholeKm > 0)
        let economy = try #require(FuelStatistics(fills: fills, rides: rides).overallKmPerLitre)
        #expect((20...60).contains(economy))
    }

    @Test func theStoreHoldsTheWholeSample() throws {
        let container = try DemoData.makeContainer(now: Self.now)
        let context = container.mainContext
        #expect(try context.fetch(FetchDescriptor<Bike>()).displayName == "Demo bike")
        #expect(try context.fetchCount(FetchDescriptor<Ride>()) == 10)
        #expect(try context.fetchCount(FetchDescriptor<ServiceRecord>()) == 1)
        let documents = try context.fetch(FetchDescriptor<BikeDocument>())
        #expect(documents.count == 2)
        #expect(documents.allSatisfy { $0.expiryDate > Self.now && ($0.attachments ?? []).isEmpty && $0.referenceNumber == nil && !$0.remindersEnabled })
        #expect(try Place.currentParked(in: context) != nil)
        #expect(try Place.pinnedPlaces(in: context).count == 2)
    }

    @Test func everyRideHasARouteAndFiguresThatMatchIt() throws {
        let container = try DemoData.makeContainer(now: Self.now)
        let rides = try container.mainContext.fetch(FetchDescriptor<Ride>())
        for ride in rides {
            let samples = try RideSampleCodec.decompress(try #require(ride.samples))
            #expect(samples.count > 100)
            #expect(samples.allSatisfy { $0.latitude != nil && $0.longitude != nil && $0.rpm != nil && $0.gear != nil })
            #expect(ride.startDate < Self.now && ride.endDate < Self.now)
            let statistics = RideStatistics(samples: samples)
            #expect(ride.topSpeed == statistics.topSpeed)
            #expect((40...100).contains(ride.topSpeed))
            #expect(ride.averageSpeed > 20 && ride.averageSpeed < ride.topSpeed)
            #expect(ride.maxRPM < 10_000)
        }
        let planned = DemoData.ridePlans.map(\.kilometres).sorted()
        for (ride, kilometres) in zip(rides.map { $0.distance / 1_000 }.sorted(), planned) {
            #expect(abs(ride - kilometres) < kilometres * 0.05)
        }
    }

    // Open ocean, hundreds of kilometres from any coast.
    @Test func everyCoordinateIsOnTheInventedRoute() throws {
        let container = try DemoData.makeContainer(now: Self.now)
        let places = try container.mainContext.fetch(FetchDescriptor<Place>()).map(\.geoCoordinate)
        let searchable = DemoPlaceSearchService().places.map(\.coordinate)
        for coordinate in DemoRoute.loop.coordinates + places + searchable {
            #expect(GeoMath.distance(coordinate, DemoRoute.centre) < 15_000)
        }
        #expect((20_000...30_000).contains(DemoRoute.loop.length))
        #expect(GeoMath.distance(DemoRoute.position(atDistance: DemoRoute.loop.length + 100).coordinate, DemoRoute.position(atDistance: 100).coordinate) < 1)
    }

    @Test func routesUseSampleRoadsAndAgreeWithTheirTurns() async throws {
        for place in DemoPlaceSearchService().places {
            let route = try #require(try await DemoRouteProvider().routes(from: DemoRoute.start, to: place.coordinate, options: RouteOptions()).first)
            let maneuvers = ManeuverClassifier.maneuvers(for: route, geometry: RouteGeometry(coordinates: route.coordinates))
            for step in route.steps.dropLast() {
                #expect(DemoRouteProvider.roads.contains(try #require(step.streetName)))
            }
            for maneuver in maneuvers {
                if maneuver.instruction.contains("left") {
                    #expect([.left, .slightLeft, .sharpLeft].contains(maneuver.type))
                }
                if maneuver.instruction.contains("right") {
                    #expect([.right, .slightRight, .sharpRight].contains(maneuver.type))
                }
            }
        }
    }

    @Test func searchAlwaysOffersSamplePlaces() async throws {
        let search = DemoPlaceSearchService()
        #expect(try await search.suggestions(for: "cafe", near: nil).map(\.title) == ["Sample cafe"])
        #expect(try await search.suggestions(for: "anything else", near: nil).count == search.places.count)
    }

    @Test func theDemoBikesPositionFollowsItsSpeed() {
        var speed = 0.0
        let provider = DemoLocationProvider { speed }
        let start = provider.fix(at: Self.now)
        provider.advance(by: 10, at: Self.now)
        #expect(provider.fix(at: Self.now) == start)
        speed = 36
        provider.advance(by: 10, at: Self.now)
        let moved = provider.fix(at: Self.now)
        let distance = GeoMath.distance(
            GeoCoordinate(latitude: start.latitude, longitude: start.longitude),
            GeoCoordinate(latitude: moved.latitude, longitude: moved.longitude)
        )
        #expect(abs(distance - 100) < 5)
    }
}
