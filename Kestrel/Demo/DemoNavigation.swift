import Foundation
import NavKit

// Navigation without location or network: made-up places, routes with made-up road names, and guidance that
// follows the route on its own.
extension NavigationServices {
    static func demo(locationProvider: DemoLocationProvider, defaults: UserDefaults) -> Self {
        NavigationServices(
            routeProvider: DemoRouteProvider(),
            placeSearch: DemoPlaceSearchService(),
            currentLocation: {
                await locationProvider.currentLocation().map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
            },
            isLocationDenied: { false },
            requestLocationAuthorization: {},
            placeName: { _ in DemoPlaceGeocoder.name },
            guidanceLocations: { SimulatedLocationProvider(route: $0) },
            defaults: defaults
        )
    }
}

enum DemoPlaces {
    struct Offset {
        let name: String
        let bearing: Double
        let metres: Double
    }

    static let address = "Sample place"
    static let home = Offset(name: "Home", bearing: 35, metres: 2_600)
    static let cafe = Offset(name: "Sample cafe", bearing: 60, metres: 3_800)
    static let searchOnly = [
        Offset(name: "Sample viewpoint", bearing: 25, metres: 6_200),
        Offset(name: "Sample fuel station", bearing: 50, metres: 1_900),
        Offset(name: "Sample lake", bearing: 70, metres: 5_400),
        Offset(name: "Sample workshop", bearing: 40, metres: 4_300),
    ]

    static func coordinate(of place: Offset) -> GeoCoordinate {
        GeoMath.destination(from: DemoRoute.start, bearing: place.bearing, distance: place.metres)
    }
}

// Offers the sample places that match, or all of them when none does, so that search always has an answer to show.
final class DemoPlaceSearchService: PlaceSearchService {
    let places = ([DemoPlaces.home, DemoPlaces.cafe] + DemoPlaces.searchOnly).map {
        PlaceResult(name: $0.name, address: DemoPlaces.address, coordinate: DemoPlaces.coordinate(of: $0))
    }

    func suggestions(for query: String, near center: GeoCoordinate?) async throws -> [PlaceSuggestion] {
        let matching = places.filter { $0.name.localizedStandardContains(query) }
        return (matching.isEmpty ? places : matching).map { PlaceSuggestion(title: $0.name, subtitle: $0.address ?? "") }
    }

    func resolve(_ suggestion: PlaceSuggestion, near center: GeoCoordinate?) async throws -> PlaceResult {
        guard let place = places.first(where: { $0.name == suggestion.title }) else { throw PlaceSearchError.notFound }
        return place
    }
}

// The shape of the NavKit fake route with neutral road names, and instructions that agree with its turns.
nonisolated struct DemoRouteProvider: RouteProvider {
    static let roads = ["Sample Road", "Example Street", "Demo Avenue", "Test Lane"]

    func routes(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions) async throws(RouteError) -> [Route] {
        guard GeoMath.distance(origin, destination) > 0 else { throw .noRoute }
        var route = FakeRouteProvider.route(from: origin, to: destination, options: options)
        route.name = Self.roads[0]
        let points = route.steps.map(\.coordinate)
        for index in route.steps.indices.dropLast() {
            let road = Self.roads[index % Self.roads.count]
            route.steps[index].streetName = road
            guard index > 0 else {
                route.steps[index].instructions = "Head out on \(road)"
                continue
            }
            let turn = GeoMath.headingChange(
                from: GeoMath.bearing(points[index - 1], points[index]),
                to: GeoMath.bearing(points[index], points[index + 1])
            )
            route.steps[index].instructions = Self.instruction(for: turn, onto: road)
        }
        return [route]
    }

    static func instruction(for turn: Double, onto road: String) -> String {
        switch ManeuverClassifier.type(forHeadingChange: turn) {
        case .left, .slightLeft, .sharpLeft: "Turn left onto \(road)"
        case .right, .slightRight, .sharpRight: "Turn right onto \(road)"
        default: "Continue onto \(road)"
        }
    }
}
