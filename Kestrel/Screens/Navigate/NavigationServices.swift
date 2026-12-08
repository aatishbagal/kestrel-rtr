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
    static let fakeOrigin = GeoCoordinate(latitude: 18.5308, longitude: 73.8475)

    var routeProvider: any RouteProvider
    var placeSearch: any PlaceSearchService
    var currentLocation: @MainActor @Sendable () async -> GeoCoordinate?
    var isLocationDenied: () -> Bool
    var requestLocationAuthorization: () -> Void
    var placeName: (GeoCoordinate) async -> String?

    static func live(locationProvider: CoreLocationProvider, geocoder: any PlaceGeocoder = MapKitPlaceGeocoder()) -> Self {
        NavigationServices(
            routeProvider: AppleRouteProvider(),
            placeSearch: MapKitPlaceSearchService(),
            currentLocation: {
                await locationProvider.currentLocation().map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
            },
            isLocationDenied: { locationProvider.isAuthorizationDenied },
            requestLocationAuthorization: locationProvider.requestAuthorization,
            placeName: { await geocoder.placeName(latitude: $0.latitude, longitude: $0.longitude) }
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
            placeName: { _ in nil }
        )
    }

    static func forLaunch(locationProvider: CoreLocationProvider, defaults: UserDefaults = .standard) -> Self {
        #if DEBUG
        if let raw = defaults.string(forKey: fakeScenarioArgument), let scenario = FakeScenario(rawValue: raw) {
            return fake(scenario)
        }
        #endif
        return live(locationProvider: locationProvider)
    }
}
