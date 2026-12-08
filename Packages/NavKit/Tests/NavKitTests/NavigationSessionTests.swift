import Foundation
import Testing
@testable import NavKit

private let fort = NavigationDestination(name: "Sinhagad Fort", coordinate: GeoCoordinate(latitude: 18.3663, longitude: 73.7559))
private let route = FakeRouteProvider.route(from: GeoCoordinate(latitude: 18.5308, longitude: 73.8475), to: fort.coordinate)

@MainActor
@Suite("NavigationSession")
struct NavigationSessionTests {
    @Test func startsInPreviewWithoutARoute() {
        let session = NavigationSession()

        #expect(session.state == .preview)
        #expect(session.route == nil)
        #expect(!session.start())
        #expect(session.state == .preview)
    }

    @Test func previewThenStartThenEnd() {
        let session = NavigationSession()
        let startDate = Date(timeIntervalSince1970: 1000)
        let endDate = Date(timeIntervalSince1970: 2000)

        session.preview(route, to: fort)
        #expect(session.state == .preview)
        #expect(session.start(at: startDate))
        #expect(session.state == .active)
        #expect(session.isActive)
        #expect(session.startedAt == startDate)

        session.end(at: endDate)
        #expect(session.state == .ended)
        #expect(session.endedAt == endDate)
        #expect(session.route == route)
    }

    @Test func previewIsIgnoredWhileActive() {
        let session = NavigationSession()
        session.preview(route, to: fort)
        session.start()

        session.preview(nil, to: nil)

        #expect(session.state == .active)
        #expect(session.route == route)
    }

    @Test func startAndEndOnlyFromTheRightStates() {
        let session = NavigationSession()
        session.end()
        #expect(session.state == .preview)

        session.preview(route, to: fort)
        session.start()
        #expect(!session.start())
        session.end()
        #expect(!session.start())
        #expect(session.state == .ended)
    }

    @Test func startsGuidanceWithProvidersAndStopsItOnEnd() async {
        let fixture = RouteFixtures.oneRightTurn
        let session = NavigationSession()
        let options = RouteOptions(avoidTolls: true)
        session.preview(fixture.route, to: fixture.destination, options: options)
        let provider = SimulatedLocationProvider(route: fixture.route) { _ in await Task.yield() }

        #expect(session.start(locations: provider, routeProvider: FakeRouteProvider()))
        let guidance = session.guidance
        #expect(guidance?.isRunning == true)
        #expect(guidance?.route == fixture.route)
        #expect(guidance?.options == options)
        #expect(guidance?.destination == fixture.destination.coordinate)

        for _ in 0..<5000 where guidance?.state.status != .arrived {
            await Task.yield()
        }
        #expect(guidance?.state.status == .arrived)
        for _ in 0..<1000 where guidance?.isRunning == true {
            await Task.yield()
        }
        #expect(guidance?.isRunning == false)

        session.end()
        #expect(guidance?.isRunning == false)

        session.preview(fixture.route, to: fixture.destination)
        #expect(session.guidance == nil)
    }

    @Test func startsWithoutGuidanceWhenNoProvidersAreGiven() {
        let session = NavigationSession()
        session.preview(route, to: fort)
        #expect(session.start())
        #expect(session.guidance == nil)
    }

    @Test func previewAfterEndingStartsAgain() {
        let session = NavigationSession()
        session.preview(route, to: fort)
        session.start()
        session.end()

        session.preview(route, to: fort)

        #expect(session.state == .preview)
        #expect(session.startedAt == nil)
        #expect(session.endedAt == nil)
        #expect(session.start())
    }
}
