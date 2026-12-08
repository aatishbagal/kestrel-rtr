import Foundation
import Testing
@testable import NavKit

@MainActor
@Suite("Simulated rides")
struct SimulatedRideTests {
    let startDate = Date(timeIntervalSince1970: 1_000_000)

    @Test func replayIsDeterministicWhenSeeded() {
        let options = RouteReplay.Options(noise: 10, seed: 7)
        var first = RouteReplay(route: RouteFixtures.roundabout.route, options: options, startDate: startDate)
        var second = RouteReplay(route: RouteFixtures.roundabout.route, options: options, startDate: startDate)
        var other = RouteReplay(route: RouteFixtures.roundabout.route, options: RouteReplay.Options(noise: 10, seed: 8), startDate: startDate)
        var firstSamples: [LocationSample] = []
        var secondSamples: [LocationSample] = []
        var otherSamples: [LocationSample] = []
        while let sample = first.nextSample() { firstSamples.append(sample) }
        while let sample = second.nextSample() { secondSamples.append(sample) }
        while let sample = other.nextSample() { otherSamples.append(sample) }
        #expect(firstSamples == secondSamples)
        #expect(firstSamples != otherSamples)
        #expect(firstSamples.count == otherSamples.count)
    }

    @Test func replayHonoursSpeedOffsetAndInterval() {
        let fixture = RouteFixtures.oneRightTurn
        var replay = RouteReplay(route: fixture.route, options: RouteReplay.Options(speed: 20, startOffset: 1500, sampleInterval: 2), startDate: startDate)
        let first = replay.nextSample()!
        let second = replay.nextSample()!
        #expect(abs(replay.distanceAlong - 1540) < 0.001)
        #expect(second.timestamp.timeIntervalSince(first.timestamp) == 2)
        #expect(first.speed == 20)
        #expect(abs((first.course ?? 0) - 90) < 0.5)
        var count = 2
        while replay.nextSample() != nil { count += 1 }
        #expect(count == 2 + 12)
        #expect(replay.isFinished)
    }

    @Test func deviationMovesTheRiderSidewaysAndBack() {
        let fixture = RouteFixtures.oneRightTurn
        let geometry = RouteGeometry(coordinates: fixture.route.coordinates)
        var replay = RouteReplay(route: fixture.route, options: RouteReplay.Options(lateralSpeed: 10), startDate: startDate)
        _ = replay.nextSample()
        replay.deviate(by: 30, to: .left)
        _ = replay.nextSample()
        _ = replay.nextSample()
        let away = replay.nextSample()!
        let projection = geometry.projections(of: away.coordinate).min { $0.distanceFromRoute < $1.distanceFromRoute }!
        #expect(abs(projection.distanceFromRoute - 30) < 0.5)
        #expect(away.coordinate.longitude < projection.coordinate.longitude)
        replay.returnToRoute()
        for _ in 0..<3 { _ = replay.nextSample() }
        #expect(replay.lateralOffset == 0)
    }

    @Test(arguments: [
        ("oneRightTurn", ["approach 1 500", "approach 1 200", "approach 1 50", "now 1", "passed 1", "approach 2 500", "approach 2 200", "approach 2 50", "arrived"]),
        ("sharpLeftAndUTurn", [
            "approach 1 500", "approach 1 200", "approach 1 50", "now 1", "passed 1",
            "approach 2 500", "approach 2 200", "approach 2 50", "now 2", "passed 2",
            "approach 3 500", "approach 3 200", "approach 3 50", "arrived",
        ]),
        ("roundabout", ["approach 1 500", "approach 1 200", "approach 1 50", "now 1", "passed 1", "approach 2 500", "approach 2 200", "approach 2 50", "arrived"]),
        ("shortThenLong", [
            "approach 1 500", "approach 1 200", "approach 1 50", "now 1", "passed 1",
            "approach 2 50", "now 2", "passed 2",
            "approach 3 500", "approach 3 200", "approach 3 50", "arrived",
        ]),
    ])
    func fullRideProducesTheExpectedEvents(id: String, expected: [String]) async {
        let fixture = RouteFixtures.all.first { $0.id == id }!
        let clock = TestClock(startDate)
        let engine = makeEngine(fixture, clock: clock)
        let events = engine.events()
        var replay = RouteReplay(route: fixture.route, startDate: startDate)
        await ride(engine, replay: &replay, clock: clock)
        #expect(engine.state.status == .arrived)
        #expect(await collect(events, after: engine) == expected)
    }

    @Test(arguments: RouteFixtures.all.map(\.id))
    func noisyRideStaysOnRouteAndAnnouncesEveryManeuver(id: String) async {
        let fixture = RouteFixtures.all.first { $0.id == id }!
        let clock = TestClock(startDate)
        let engine = makeEngine(fixture, clock: clock)
        let events = engine.events()
        var replay = RouteReplay(route: fixture.route, options: RouteReplay.Options(noise: 5, seed: 42), startDate: startDate)
        await ride(engine, replay: &replay, clock: clock)
        let labels = await collect(events, after: engine)
        #expect(!labels.contains("offRoute"))
        #expect(labels.last == "arrived")
        #expect(labels.filter { $0 == "arrived" }.count == 1)
        for index in 1..<(engine.maneuvers.count - 1) {
            let now = labels.firstIndex(of: "now \(index)")
            let passed = labels.firstIndex(of: "passed \(index)")
            #expect(now != nil && passed != nil && now! < passed!, "\(id) maneuver \(index)")
            #expect(labels.filter { $0 == "now \(index)" }.count == 1)
            #expect(labels.filter { $0 == "passed \(index)" }.count == 1)
        }
        #expect(Set(labels).count == labels.count)
    }

    @Test(arguments: RouteFixtures.all.map(\.id))
    func deviationReroutesOnceAndStillArrives(id: String) async {
        let fixture = RouteFixtures.all.first { $0.id == id }!
        let clock = TestClock(startDate)
        let engine = makeEngine(fixture, provider: FakeRouteProvider(), clock: clock)
        let events = engine.events()
        var replay = RouteReplay(route: fixture.route, startDate: startDate)
        await ride(engine, replay: &replay, clock: clock) { count, replay in
            if count == 20 {
                replay.deviate(by: 150, to: .right)
            }
        }
        let labels = await collect(events, after: engine)
        #expect(labels.filter { $0 == "offRoute" }.count == 1)
        let offRoute = labels.firstIndex(of: "offRoute")
        #expect(offRoute != nil)
        if let offRoute {
            #expect(Array(labels[offRoute...].prefix(3)) == ["offRoute", "rerouting", "rerouted"])
        }
        #expect(labels.last == "arrived")
        #expect(engine.route.id != fixture.route.id)
    }

    @Test func providerReplaysTheRouteAndFollowsReroutes() async {
        let fixture = RouteFixtures.oneRightTurn
        let provider = SimulatedLocationProvider(route: fixture.route, startDate: startDate) { _ in await Task.yield() }
        var expected = RouteReplay(route: fixture.route, startDate: startDate)
        var samples: [LocationSample] = []
        for await sample in provider.samples() {
            samples.append(sample)
            #expect(sample == expected.nextSample())
        }
        #expect(expected.nextSample() == nil)
        #expect(samples.count > 100)
        #expect(provider.isFinished)

        provider.playbackRate = 20
        #expect(provider.playbackRate == 8)
        let detour = RouteFixtures.shortThenLong.route
        provider.guidanceDidReroute(to: detour)
        #expect(provider.replay.route.id == detour.id)
        provider.followsReroutes = false
        provider.guidanceDidReroute(to: fixture.route)
        #expect(provider.replay.route.id == detour.id)
    }
}
