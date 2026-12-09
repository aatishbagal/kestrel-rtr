import Foundation
import Testing
@testable import NavKit

private actor RecordingRouteProvider: RouteProvider {
    private(set) var requests: [RouteOptions] = []
    var failure: RouteError?

    init(failure: RouteError? = nil) {
        self.failure = failure
    }

    func routes(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions) async throws(RouteError) -> [Route] {
        requests.append(options)
        if let failure {
            throw failure
        }
        return [FakeRouteProvider.route(from: origin, to: destination, options: options)]
    }
}

private let start = GeoCoordinate(latitude: 18.5308, longitude: 73.8475)
private let fort = NavigationDestination(name: "Sinhagad Fort", coordinate: GeoCoordinate(latitude: 18.3663, longitude: 73.7559))

@MainActor
@Suite("RoutePlanner")
struct RoutePlannerTests {
    @Test func planningLoadsARoute() async {
        let provider = RecordingRouteProvider()
        let planner = RoutePlanner(provider: provider) { start }

        planner.plan(to: fort, options: RouteOptions(avoidTolls: true))
        #expect(planner.phase == .loading)
        await planner.requestTask?.value

        #expect(planner.phase == .loaded)
        #expect(planner.route?.coordinates.last == fort.coordinate)
        #expect(await provider.requests == [RouteOptions(avoidTolls: true)])
    }

    @Test func togglingAvoidOptionsRequestsANewRoute() async {
        let provider = RecordingRouteProvider()
        let planner = RoutePlanner(provider: provider) { start }

        planner.plan(to: fort, options: RouteOptions())
        await planner.requestTask?.value
        let first = planner.route

        planner.options.avoidTolls = true
        await planner.requestTask?.value
        planner.options.avoidHighways = true
        await planner.requestTask?.value

        #expect(await provider.requests == [
            RouteOptions(),
            RouteOptions(avoidTolls: true),
            RouteOptions(avoidTolls: true, avoidHighways: true),
        ])
        #expect(planner.route != first)
        #expect(planner.phase == .loaded)
    }

    @Test func settingTheSameOptionDoesNotRequestAgain() async {
        let provider = RecordingRouteProvider()
        let planner = RoutePlanner(provider: provider) { start }

        planner.plan(to: fort, options: RouteOptions())
        await planner.requestTask?.value
        planner.options.avoidTolls = false
        await planner.requestTask?.value

        #expect(await provider.requests.count == 1)
    }

    @Test func togglingWithoutADestinationDoesNotRequest() async {
        let provider = RecordingRouteProvider()
        let planner = RoutePlanner(provider: provider) { start }

        planner.options.avoidHighways = true
        await planner.requestTask?.value

        #expect(await provider.requests.isEmpty)
        #expect(planner.phase == .idle)
    }

    @Test func failuresSurfaceAsPhase() async {
        let planner = RoutePlanner(provider: RecordingRouteProvider(failure: .offline)) { start }

        planner.plan(to: fort, options: RouteOptions())
        await planner.requestTask?.value

        #expect(planner.phase == .failed(.offline))
        #expect(planner.routes.isEmpty)
    }

    @Test func missingLocationNeedsLocation() async {
        let provider = RecordingRouteProvider()
        let planner = RoutePlanner(provider: provider) { nil }

        planner.plan(to: fort, options: RouteOptions())
        await planner.requestTask?.value

        #expect(planner.phase == .needsLocation)
        #expect(await provider.requests.isEmpty)
    }

    @Test func clearingCancelsAndResets() async {
        let planner = RoutePlanner(provider: FakeRouteProvider(.slow(.seconds(5)))) { start }

        planner.plan(to: fort, options: RouteOptions())
        let pending = planner.requestTask
        planner.clear()
        await pending?.value

        #expect(planner.phase == .idle)
        #expect(planner.destination == nil)
        #expect(planner.routes.isEmpty)
    }
}
