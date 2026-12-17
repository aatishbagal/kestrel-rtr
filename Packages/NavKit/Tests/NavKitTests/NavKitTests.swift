import Foundation
import MapKit
import Testing
@testable import NavKit

private let origin = GeoCoordinate(latitude: 18.5308, longitude: 73.8475)
private let destination = GeoCoordinate(latitude: 18.3663, longitude: 73.7559)

@Suite("AppleRouteProvider")
struct AppleRouteProviderTests {
    @Test(arguments: [(false, false), (true, false), (false, true), (true, true)])
    func requestMapsOptions(avoidTolls: Bool, avoidHighways: Bool) {
        let request = AppleRouteProvider.request(from: origin, to: destination, options: RouteOptions(avoidTolls: avoidTolls, avoidHighways: avoidHighways))

        #expect(request.transportType == .automobile)
        #expect(request.requestsAlternateRoutes)
        #expect(request.tollPreference == (avoidTolls ? .avoid : .any))
        #expect(request.highwayPreference == (avoidHighways ? .avoid : .any))
        #expect(request.source?.location.coordinate.latitude == origin.latitude)
        #expect(request.source?.location.coordinate.longitude == origin.longitude)
        #expect(request.destination?.location.coordinate.latitude == destination.latitude)
        #expect(request.destination?.location.coordinate.longitude == destination.longitude)
    }

    @Test(arguments: [
        (MKError.Code.directionsNotFound, RouteError.noRoute),
        (.placemarkNotFound, .noRoute),
        (.loadingThrottled, .throttled),
        (.serverFailure, .unknown),
        (.unknown, .unknown),
        (.decodingFailed, .unknown),
    ])
    func mapKitErrorsMap(code: MKError.Code, expected: RouteError) {
        let error = NSError(domain: MKErrorDomain, code: Int(code.rawValue))
        #expect(AppleRouteProvider.routeError(for: error) == expected)
    }

    @Test(arguments: [
        (NSURLErrorNotConnectedToInternet, RouteError.offline),
        (NSURLErrorNetworkConnectionLost, .offline),
        (NSURLErrorTimedOut, .offline),
        (NSURLErrorCancelled, .cancelled),
        (NSURLErrorBadServerResponse, .unknown),
    ])
    func urlErrorsMap(code: Int, expected: RouteError) {
        #expect(AppleRouteProvider.routeError(for: URLError(URLError.Code(rawValue: code))) == expected)
    }

    @Test func serverFailureCausedByLostConnectionIsOffline() {
        let underlying = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        let error = NSError(domain: MKErrorDomain, code: Int(MKError.Code.serverFailure.rawValue), userInfo: [NSUnderlyingErrorKey: underlying])
        #expect(AppleRouteProvider.routeError(for: error) == .offline)
    }

    @Test func cancellationAndUnknownErrorsMap() {
        #expect(AppleRouteProvider.routeError(for: CancellationError()) == .cancelled)
        #expect(AppleRouteProvider.routeError(for: NSError(domain: "Elsewhere", code: 1)) == .unknown)
    }
}

@Suite("FakeRouteProvider")
struct FakeRouteProviderTests {
    @Test func returnsMultiStepRouteEndingAtDestination() async throws {
        let routes = try await FakeRouteProvider().routes(from: origin, to: destination, options: RouteOptions())
        let route = try #require(routes.first)

        #expect(route.steps.count == 5)
        #expect(route.coordinates.first == origin)
        #expect(route.coordinates.last == destination)
        #expect(route.distance > origin.distance(to: destination))
        #expect(route.expectedTravelTime > 0)
        #expect(route.steps.first?.streetName == "Fergusson College Road")
    }

    @Test func avoidingHighwaysMakesALongerSlowerRoute() {
        let direct = FakeRouteProvider.route(from: origin, to: destination)
        let avoiding = FakeRouteProvider.route(from: origin, to: destination, options: RouteOptions(avoidHighways: true))

        #expect(avoiding.distance > direct.distance)
        #expect(avoiding.expectedTravelTime > direct.expectedTravelTime)
        #expect(!avoiding.hasHighways)
    }

    @Test(arguments: [
        (FakeRouteProvider.Behaviour.noRoute, RouteError.noRoute),
        (.offline, .offline),
        (.throttled, .throttled),
    ])
    func failingBehavioursThrow(behaviour: FakeRouteProvider.Behaviour, expected: RouteError) async {
        await #expect(throws: expected) {
            try await FakeRouteProvider(behaviour).routes(from: origin, to: destination, options: RouteOptions())
        }
    }
}
