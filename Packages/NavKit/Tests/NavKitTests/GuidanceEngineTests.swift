import Foundation
import Testing
@testable import NavKit

@MainActor
@Suite("GuidanceEngine")
struct GuidanceEngineTests {
    let fixture = RouteFixtures.oneRightTurn
    let speed = 40 / 3.6

    @Test func startsWithTheWholeRouteAhead() {
        let clock = TestClock()
        let engine = makeEngine(fixture, clock: clock)
        #expect(engine.state.status == .onRoute)
        #expect(abs(engine.state.remainingDistance - 2000) < 1)
        #expect(abs(engine.state.remainingTime - fixture.route.expectedTravelTime) < 0.001)
        #expect(engine.state.nextManeuver?.maneuver.type == .right)
        #expect(engine.state.snappedCoordinate == nil)
    }

    @Test(arguments: [0.0, 500, 1200, 1700])
    func remainingDistanceAndTimeScaleWithProgress(along: Double) {
        let clock = TestClock()
        let engine = makeEngine(fixture, clock: clock)
        engine.ingest(sample(point(on: fixture, at: along), at: 0))
        let remaining = 2000 - along
        #expect(abs(engine.state.distanceAlongRoute - along) < 1)
        #expect(abs(engine.state.remainingDistance - remaining) < 1)
        #expect(abs(engine.state.remainingTime - fixture.route.expectedTravelTime * remaining / 2000) < 0.5)
        #expect(abs(engine.state.estimatedArrival.timeIntervalSince(clock.date) - engine.state.remainingTime) < 0.001)
    }

    @Test func reportsTheNextManeuverAndItsDistance() {
        let engine = makeEngine(fixture)
        engine.ingest(sample(point(on: fixture, at: 900), at: 0))
        let next = engine.state.nextManeuver
        #expect(next?.maneuver.type == .right)
        #expect(next?.maneuver.arrow == .right)
        #expect(next?.maneuver.instruction == "Turn right onto East Lane")
        #expect(next?.maneuver.streetName == "East Lane")
        #expect(abs((next?.distance ?? 0) - 300) < 1)
        #expect(engine.state.currentStepIndex == 0)
        #expect(engine.state.followingManeuver == nil)
    }

    @Test func includesTheManeuverAfterNextOnlyWhenClose() {
        let fixture = RouteFixtures.shortThenLong
        let engine = makeEngine(fixture)
        engine.ingest(sample(point(on: fixture, at: 400), at: 0))
        #expect(engine.state.nextManeuver?.maneuver.type == .right)
        #expect(engine.state.followingManeuver?.maneuver.type == .left)
        #expect(abs((engine.state.followingManeuver?.distance ?? 0) - 240) < 1)

        engine.ingest(sample(point(on: fixture, at: 700), at: 30))
        #expect(engine.state.nextManeuver?.maneuver.type == .arrive)
        #expect(engine.state.followingManeuver == nil)
    }

    @Test func ignoresPoorAccuracyAndBackwardsTime() {
        let engine = makeEngine(fixture)
        engine.ingest(sample(point(on: fixture, at: 300), at: 10))
        let state = engine.state
        engine.ingest(sample(point(on: fixture, at: 600), at: 11, accuracy: 80))
        engine.ingest(sample(point(on: fixture, at: 600), at: 5))
        #expect(engine.state == state)
    }

    @Test func firesApproachingEventsOnceInOrder() async {
        let engine = makeEngine(fixture)
        let events = engine.events()
        for along in [600.0, 700, 1000, 1010, 1160, 1170, 1190, 1195, 1220, 1230] {
            engine.ingest(sample(point(on: fixture, at: along), at: along / speed))
        }
        #expect(await collect(events, after: engine) == ["approach 1 500", "approach 1 200", "approach 1 50", "now 1", "passed 1"])
    }

    @Test func collapsesTiersCrossedTogether() async {
        let engine = makeEngine(fixture)
        let events = engine.events()
        engine.ingest(sample(point(on: fixture, at: 0), at: 0))
        engine.ingest(sample(point(on: fixture, at: 1100), at: 100))
        #expect(await collect(events, after: engine) == ["approach 1 200"])
    }

    @Test func scalesAnnouncementsWithSpeed() async {
        let fast = makeEngine(fixture)
        let fastEvents = fast.events()
        fast.ingest(sample(point(on: fixture, at: 300), at: 0, speed: 80 / 3.6))
        #expect(await collect(fastEvents, after: fast) == ["approach 1 500"])

        let slow = makeEngine(fixture)
        let slowEvents = slow.events()
        slow.ingest(sample(point(on: fixture, at: 900), at: 0, speed: 20 / 3.6))
        #expect(await collect(slowEvents, after: slow) == [])
    }

    @Test func startingPartWayDoesNotReportPassedManeuvers() async {
        let engine = makeEngine(fixture)
        let events = engine.events()
        engine.ingest(sample(point(on: fixture, at: 1600), at: 0))
        #expect(engine.state.currentStepIndex == 1)
        #expect(await collect(events, after: engine) == ["approach 2 500"])
    }

    @Test func arrivesNearTheEndAndIgnoresLaterSamples() async {
        let engine = makeEngine(fixture)
        let events = engine.events()
        engine.ingest(sample(point(on: fixture, at: 1900), at: 0))
        engine.ingest(sample(point(on: fixture, at: 1975), at: 7))
        #expect(engine.state.status == .arrived)
        #expect(engine.state.nextManeuver == nil)
        engine.ingest(sample(point(on: fixture, at: 1990), at: 8))
        engine.ingest(sample(point(on: fixture, at: 1990, offset: 300), at: 9))
        #expect(await collect(events, after: engine) == ["approach 2 200", "arrived"])
    }

    @Test func goesOffRouteAfterConsecutiveSamples() async {
        let provider = ScriptedRouteProvider([.failure(.offline)])
        let engine = makeEngine(fixture, provider: provider)
        let events = engine.events()
        engine.ingest(sample(point(on: fixture, at: 100), at: 0))
        engine.ingest(sample(point(on: fixture, at: 110, offset: 80), at: 1))
        engine.ingest(sample(point(on: fixture, at: 120, offset: 80), at: 2))
        #expect(engine.state.status == .onRoute)
        engine.ingest(sample(point(on: fixture, at: 130, offset: 80), at: 3))
        #expect(engine.state.status == .rerouting)
        await engine.rerouteTask?.value
        #expect(engine.state.status == .offRoute)
        #expect(await provider.requests.count == 1)
        #expect(await collect(events, after: engine) == ["offRoute", "rerouting", "rerouteFailed"])
    }

    @Test func aSingleStraySampleDoesNotCount() {
        let engine = makeEngine(fixture)
        engine.ingest(sample(point(on: fixture, at: 100), at: 0))
        engine.ingest(sample(point(on: fixture, at: 110, offset: 80), at: 1))
        engine.ingest(sample(point(on: fixture, at: 120, offset: 80), at: 2))
        engine.ingest(sample(point(on: fixture, at: 130), at: 3))
        engine.ingest(sample(point(on: fixture, at: 140, offset: 80), at: 4))
        engine.ingest(sample(point(on: fixture, at: 150, offset: 80), at: 5))
        #expect(engine.state.status == .onRoute)
        #expect(abs(engine.state.distanceAlongRoute - 130) < 1)
    }

    @Test func staysOnRouteWhileStationary() {
        let engine = makeEngine(fixture)
        engine.ingest(sample(point(on: fixture, at: 100), at: 0))
        for second in 1...10 {
            engine.ingest(sample(point(on: fixture, at: 100, offset: 80), at: Double(second), speed: 0.3))
        }
        #expect(engine.state.status == .onRoute)
        #expect(engine.rerouteTask == nil)
    }

    @Test func returningBeforeTheRerouteCompletesCancelsIt() async {
        let engine = makeEngine(fixture, provider: HangingRouteProvider())
        let events = engine.events()
        engine.ingest(sample(point(on: fixture, at: 100), at: 0))
        for second in 1...3 {
            engine.ingest(sample(point(on: fixture, at: 100 + Double(second) * 10, offset: 80), at: Double(second)))
        }
        #expect(engine.state.status == .rerouting)
        let task = engine.rerouteTask
        engine.ingest(sample(point(on: fixture, at: 140), at: 4))
        #expect(engine.state.status == .onRoute)
        #expect(engine.rerouteTask == nil)
        await task?.value
        #expect(engine.state.status == .onRoute)
        #expect(engine.state.routeID == fixture.route.id)
        #expect(await collect(events, after: engine) == ["offRoute", "rerouting"])
    }

    @Test func reroutesToTheOriginalDestinationAndResets() async {
        let clock = TestClock()
        let detour = FakeRouteProvider.route(from: point(on: fixture, at: 130, offset: 80), to: fixture.destination.coordinate)
        let provider = ScriptedRouteProvider([.success([detour])])
        let engine = makeEngine(fixture, provider: provider, clock: clock)
        let events = engine.events()
        engine.ingest(sample(point(on: fixture, at: 100), at: 0))
        for second in 1...3 {
            engine.ingest(sample(point(on: fixture, at: 100 + Double(second) * 10, offset: 80), at: Double(second)))
        }
        await engine.rerouteTask?.value
        #expect(engine.state.status == .onRoute)
        #expect(engine.state.routeID == detour.id)
        #expect(engine.route == detour)
        #expect(engine.state.distanceAlongRoute == 0)
        #expect(engine.state.currentStepIndex == 0)
        #expect(await provider.requests == [point(on: fixture, at: 130, offset: 80)])
        #expect(await collect(events, after: engine) == ["offRoute", "rerouting", "rerouted"])
    }

    @Test func throttlesAndBacksOffReroutes() async {
        let clock = TestClock()
        let provider = ScriptedRouteProvider([.failure(.offline), .failure(.offline), .failure(.offline), .failure(.offline)])
        let engine = makeEngine(fixture, provider: provider, clock: clock)
        engine.ingest(sample(point(on: fixture, at: 100), at: 0))

        var second = 0.0
        func away(for seconds: Double) async {
            let end = second + seconds
            while second < end {
                second += 1
                clock.date = Date(timeIntervalSince1970: 1_000_000 + second)
                engine.ingest(sample(point(on: fixture, at: 100, offset: 100), at: second))
                await engine.rerouteTask?.value
            }
        }

        await away(for: 3)
        #expect(await provider.requests.count == 1)
        #expect(engine.state.rerouteFailures == 1)
        await away(for: 14)
        #expect(await provider.requests.count == 1)
        await away(for: 1)
        #expect(await provider.requests.count == 2)
        await away(for: 29)
        #expect(await provider.requests.count == 2)
        await away(for: 1)
        #expect(await provider.requests.count == 3)
        #expect(engine.state.status == .rerouteFailed)
        await away(for: 59)
        #expect(await provider.requests.count == 3)
        await away(for: 1)
        #expect(await provider.requests.count == 4)
        #expect(engine.state.status == .rerouteFailed)
        await away(for: 300)
        #expect(await provider.requests.count == 6)
    }

    @Test func throttledErrorsBackOffLonger() async {
        let clock = TestClock()
        let provider = ScriptedRouteProvider([.failure(.throttled), .failure(.offline)])
        let engine = makeEngine(fixture, provider: provider, clock: clock)
        engine.ingest(sample(point(on: fixture, at: 100), at: 0))
        for second in 1...62 {
            clock.date = Date(timeIntervalSince1970: 1_000_000 + Double(second))
            engine.ingest(sample(point(on: fixture, at: 100, offset: 100), at: Double(second)))
            await engine.rerouteTask?.value
            if second == 62 {
                #expect(await provider.requests.count == 1)
            }
        }
        clock.date = Date(timeIntervalSince1970: 1_000_000 + 63)
        engine.ingest(sample(point(on: fixture, at: 100, offset: 100), at: 63))
        await engine.rerouteTask?.value
        #expect(await provider.requests.count == 2)
    }

    @Test func neverRequestsWhileOnRoute() async {
        let provider = ScriptedRouteProvider([])
        let engine = makeEngine(fixture, provider: provider)
        for along in stride(from: 0.0, through: 1900, by: 11) {
            engine.ingest(sample(point(on: fixture, at: along), at: along / speed))
        }
        #expect(engine.rerouteTask == nil)
        #expect(await provider.requests.isEmpty)
    }

    @Test func doesNotRepeatAnnouncementsForTheSameManeuverAfterAReroute() async {
        let clock = TestClock()
        let detourStart = point(on: fixture, at: 800, offset: 60)
        let detour = RouteFixtures.make(id: "detour", name: "Detour", summary: "", from: detourStart, legs: [
            .init("Head north", streetName: "Fixture Road", pieces: [.straight(bearing: 0, length: GeoMath.distance(detourStart, point(on: fixture, at: 1150, offset: 60)))]),
        ])
        var rejoin = detour.route
        rejoin.coordinates.append(contentsOf: [point(on: fixture, at: 1150), point(on: fixture, at: 1200)] + Array(fixture.route.coordinates.drop { GeoMath.distance($0, point(on: fixture, at: 1200)) > 1 }.dropFirst()))
        rejoin.steps = [
            RouteStep(instructions: "Head north", distance: 400, coordinate: detourStart),
            RouteStep(instructions: "Turn right onto East Lane", distance: 800, coordinate: point(on: fixture, at: 1200), streetName: "East Lane"),
            RouteStep(instructions: "Arrive", distance: 0, coordinate: fixture.destination.coordinate),
        ]
        let provider = ScriptedRouteProvider([.success([rejoin])])
        let engine = makeEngine(fixture, provider: provider, clock: clock)
        let events = engine.events()
        engine.ingest(sample(point(on: fixture, at: 650), at: 0))
        engine.ingest(sample(point(on: fixture, at: 720), at: 5))
        for second in 6...8 {
            engine.ingest(sample(point(on: fixture, at: 800, offset: 60), at: Double(second)))
        }
        await engine.rerouteTask?.value
        #expect(engine.maneuvers.map(\.type) == [.depart, .right, .arrive])
        engine.ingest(sample(point(on: fixture, at: 820, offset: 60), at: 10))
        engine.ingest(sample(point(on: fixture, at: 1100, offset: 60), at: 25))
        #expect(await collect(events, after: engine) == ["approach 1 500", "offRoute", "rerouting", "rerouted", "approach 1 200"])
    }

    @Test func stopEndsTheEventStream() async {
        let engine = makeEngine(fixture)
        let events = engine.events()
        engine.stop()
        engine.ingest(sample(point(on: fixture, at: 1100), at: 0))
        var count = 0
        for await _ in events {
            count += 1
        }
        #expect(count == 0)
        #expect(!engine.isRunning)
    }
}
