import Foundation
import NavKit
import Testing
@testable import Kestrel

private func makeDefaults() -> UserDefaults {
    let suite = "kestrel.tests.navigate.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

private func destination(_ index: Int) -> NavigationDestination {
    NavigationDestination(name: "Place \(index)", coordinate: GeoCoordinate(latitude: 18.4 + Double(index) * 0.01, longitude: 73.8))
}

@Suite("RecentDestinations")
struct RecentDestinationsTests {
    @Test func newestComesFirst() {
        let recents = RecentDestinations(defaults: makeDefaults())

        recents.add(destination(1))
        recents.add(destination(2))
        recents.add(destination(3))

        #expect(recents.destinations.map(\.name) == ["Place 3", "Place 2", "Place 1"])
    }

    @Test func capsAtTenDroppingTheOldest() {
        let recents = RecentDestinations(defaults: makeDefaults())

        for index in 1...12 {
            recents.add(destination(index))
        }

        #expect(recents.destinations.count == RecentDestinations.limit)
        #expect(recents.destinations.first?.name == "Place 12")
        #expect(recents.destinations.last?.name == "Place 3")
    }

    @Test func revisitingMovesToTheFrontWithoutDuplicating() {
        let recents = RecentDestinations(defaults: makeDefaults())
        recents.add(destination(1))
        recents.add(destination(2))
        recents.add(destination(3))

        var renamed = destination(1)
        renamed.name = "Sinhagad Fort"
        renamed.coordinate.longitude += 0.0001
        recents.add(renamed)

        #expect(recents.destinations.map(\.name) == ["Sinhagad Fort", "Place 3", "Place 2"])
    }

    @Test func persistsAcrossLaunches() {
        let defaults = makeDefaults()
        RecentDestinations(defaults: defaults).add(destination(1))
        RecentDestinations(defaults: defaults).add(destination(2))

        #expect(RecentDestinations(defaults: defaults).destinations.map(\.name) == ["Place 2", "Place 1"])
    }
}

@MainActor
private func settle(_ planner: RoutePlanner) async {
    for _ in 0..<200 where planner.phase == .loading {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
@Suite("NavigationServices")
struct NavigationServicesTests {
    @Test func launchArgumentSelectsFakes() async {
        let defaults = makeDefaults()
        defaults.set("locationDenied", forKey: NavigationServices.fakeScenarioArgument)

        let services = NavigationServices.forLaunch(locationProvider: CoreLocationProvider(), defaults: defaults)

        #expect(services.isLocationDenied())
        #expect(await services.currentLocation() == nil)
        #expect(services.routeProvider is FakeRouteProvider)
    }

    @Test func withoutTheArgumentServicesAreLive() {
        let services = NavigationServices.forLaunch(locationProvider: CoreLocationProvider(), defaults: makeDefaults())

        #expect(services.routeProvider is AppleRouteProvider)
        #expect(services.placeSearch is MapKitPlaceSearchService)
        #expect(services.guidanceLocations(FakeRouteProvider.route(from: NavigationServices.fakeOrigin, to: NavigationServices.fakeOrigin)) is CoreLocationSampleProvider)
    }

    @Test func simulateArgumentRidesTheRouteWithLiveRouting() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: NavigationServices.simulateArgument)
        let route = FakeRouteProvider.route(from: NavigationServices.fakeOrigin, to: GeoCoordinate(latitude: 18.5, longitude: 73.85))

        let services = NavigationServices.forLaunch(locationProvider: CoreLocationProvider(), defaults: defaults)
        let provider = services.guidanceLocations(route) as? SimulatedLocationProvider

        #expect(services.routeProvider is AppleRouteProvider)
        #expect(provider?.replay.route == route)
    }

    @Test func fakesRideTheRouteWithoutGPS() {
        let route = FakeRouteProvider.route(from: NavigationServices.fakeOrigin, to: GeoCoordinate(latitude: 18.5, longitude: 73.85))
        #expect(NavigationServices.fake(.route).guidanceLocations(route) is SimulatedLocationProvider)
    }

    @Test(arguments: [
        (NavigationServices.FakeScenario.noRoute, RouteError.noRoute),
        (.offline, .offline),
        (.throttled, .throttled),
    ])
    func fakeScenariosFailAsNamed(scenario: NavigationServices.FakeScenario, expected: RouteError) async {
        let services = NavigationServices.fake(scenario)
        await #expect(throws: expected) {
            try await services.routeProvider.routes(from: NavigationServices.fakeOrigin, to: NavigationServices.fakeOrigin, options: RouteOptions())
        }
    }

    @Test func avoidTogglesInThePreviewRequestANewRoute() async {
        let planner = RoutePlanner(provider: NavigationServices.fake(.route).routeProvider) { NavigationServices.fakeOrigin }
        let fort = NavigationDestination(name: "Sinhagad Fort", coordinate: GeoCoordinate(latitude: 18.3663, longitude: 73.7559))

        planner.plan(to: fort, options: RouteOptions())
        await settle(planner)
        let direct = planner.route

        planner.options.avoidHighways = true
        #expect(planner.phase == .loading)
        await settle(planner)

        #expect(planner.phase == .loaded)
        #expect(planner.route?.distance ?? 0 > direct?.distance ?? .infinity)
    }
}
