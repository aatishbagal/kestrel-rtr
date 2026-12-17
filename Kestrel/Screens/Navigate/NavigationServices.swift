import Foundation
import NavKit

struct NavigationServices {
    enum FakeScenario: String, CaseIterable, Identifiable {
        case route
        case slow
        case noRoute
        case offline
        case throttled
        case locationDenied

        var id: Self { self }
    }

    // Launch with `-KestrelNavigationFake <scenario>` to use the fakes instead of MapKit and GPS.
    static let fakeScenarioArgument = "KestrelNavigationFake"
    // Launch with `-KestrelNavigationSimulate YES` to ride the started route with the simulated location provider.
    static let simulateArgument = "KestrelNavigationSimulate"
    // With simulate, launch with `-KestrelNavigationFixture <id>` to ride a guidance fixture instead of the planned route.
    static let fixtureArgument = "KestrelNavigationFixture"
    // With simulate, launch with `-KestrelNavigationReroute <route|offline|throttled|slow>` to choose how reroutes answer.
    static let rerouteArgument = "KestrelNavigationReroute"
    static let fakeOrigin = GeoCoordinate(latitude: 18.5308, longitude: 73.8475)

    var routeProvider: any RouteProvider
    var placeSearch: any PlaceSearchService
    var currentLocation: @MainActor @Sendable () async -> GeoCoordinate?
    var isLocationDenied: () -> Bool
    var requestLocationAuthorization: () -> Void
    var placeName: (GeoCoordinate) async -> String?
    var guidanceLocations: @MainActor (Route) -> any LocationSampleProvider
    var guidanceRouteProvider: (any RouteProvider)?
    var fixture: RouteFixture?
    var defaults = UserDefaults.standard

    var rerouteProvider: any RouteProvider {
        guidanceRouteProvider ?? routeProvider
    }

    static func live(locationProvider: CoreLocationProvider, geocoder: any PlaceGeocoder = MapKitPlaceGeocoder()) -> Self {
        NavigationServices(
            routeProvider: AppleRouteProvider(),
            placeSearch: MapKitPlaceSearchService(),
            currentLocation: {
                await locationProvider.currentLocation().map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
            },
            isLocationDenied: { locationProvider.isAuthorizationDenied },
            requestLocationAuthorization: locationProvider.requestAuthorization,
            placeName: { await geocoder.placeName(latitude: $0.latitude, longitude: $0.longitude) },
            guidanceLocations: { _ in CoreLocationSampleProvider(requestAuthorization: locationProvider.requestAuthorization) }
        )
    }

    static func fake(_ scenario: FakeScenario) -> Self {
        let behaviour: FakeRouteProvider.Behaviour = switch scenario {
        case .route, .locationDenied: .route
        case .slow: .slow(FakeRouteProvider.slowDelay)
        case .noRoute: .noRoute
        case .offline: .offline
        case .throttled: .throttled
        }
        return NavigationServices(
            routeProvider: FakeRouteProvider(behaviour),
            placeSearch: FakePlaceSearchService(failure: scenario == .offline ? .offline : nil),
            currentLocation: { scenario == .locationDenied ? nil : fakeOrigin },
            isLocationDenied: { scenario == .locationDenied },
            requestLocationAuthorization: {},
            placeName: { _ in nil },
            guidanceLocations: { SimulatedLocationProvider(route: $0) }
        )
    }

    static func forLaunch(locationProvider: CoreLocationProvider, defaults: UserDefaults = .standard) -> Self {
        var services = live(locationProvider: locationProvider)
        #if DEBUG
        if let raw = defaults.string(forKey: fakeScenarioArgument), let scenario = FakeScenario(rawValue: raw) {
            services = fake(scenario)
        }
        if defaults.bool(forKey: simulateArgument) {
            services.guidanceLocations = { SimulatedLocationProvider(route: $0) }
            if let id = defaults.string(forKey: fixtureArgument) {
                services.fixture = RouteFixtures.all.first { $0.id == id }
                services.guidanceRouteProvider = FakeRouteProvider(.route)
            }
            if let raw = defaults.string(forKey: rerouteArgument), let behaviour = NavigationSimulator.RerouteBehaviour(rawValue: raw) {
                services.guidanceRouteProvider = behaviour.provider
            }
        }
        #endif
        return services
    }
}
