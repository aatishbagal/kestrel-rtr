import Foundation
@testable import NavKit

@MainActor
final class TestClock {
    var date: Date

    init(_ date: Date = Date(timeIntervalSince1970: 1_000_000)) {
        self.date = date
    }

    func advance(by seconds: TimeInterval) {
        date = date.addingTimeInterval(seconds)
    }
}

actor ScriptedRouteProvider: RouteProvider {
    private var results: [Result<[Route], RouteError>]
    private(set) var requests: [GeoCoordinate] = []

    init(_ results: [Result<[Route], RouteError>]) {
        self.results = results
    }

    func routes(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions) async throws(RouteError) -> [Route] {
        requests.append(origin)
        let result = results.isEmpty ? .failure(.unknown) : results.removeFirst()
        return try result.get()
    }
}

struct HangingRouteProvider: RouteProvider {
    func routes(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions) async throws(RouteError) -> [Route] {
        do {
            try await Task.sleep(for: .seconds(3600))
        } catch {
            throw .cancelled
        }
        throw .unknown
    }
}

extension GuidanceEvent.Kind {
    var label: String {
        switch self {
        case .approachingManeuver(let maneuver, let announcementDistance, _):
            "approach \(maneuver.stepIndex) \(Int(announcementDistance))"
        case .maneuverNow(let maneuver):
            "now \(maneuver.stepIndex)"
        case .passedManeuver(let maneuver):
            "passed \(maneuver.stepIndex)"
        case .offRoute:
            "offRoute"
        case .rerouting:
            "rerouting"
        case .rerouted:
            "rerouted"
        case .rerouteFailed:
            "rerouteFailed"
        case .arrived:
            "arrived"
        }
    }
}

@MainActor
func collect(_ events: AsyncStream<GuidanceEvent>, after engine: GuidanceEngine) async -> [String] {
    engine.stop()
    var labels: [String] = []
    for await event in events {
        labels.append(event.kind.label)
    }
    return labels
}

func sample(
    _ coordinate: GeoCoordinate,
    at seconds: TimeInterval,
    accuracy: Double = 5,
    speed: Double? = 40 / 3.6,
    course: Double? = nil
) -> LocationSample {
    LocationSample(
        coordinate: coordinate,
        horizontalAccuracy: accuracy,
        speed: speed,
        course: course,
        timestamp: Date(timeIntervalSince1970: 1_000_000 + seconds)
    )
}

func point(on fixture: RouteFixture, at distance: Double, offset: Double = 0) -> GeoCoordinate {
    let geometry = RouteGeometry(coordinates: fixture.route.coordinates)
    let base = geometry.coordinate(atDistance: distance)!
    guard offset != 0 else { return base }
    let bearing = geometry.bearing(atDistance: distance)!
    return GeoMath.destination(from: base, bearing: bearing + (offset > 0 ? 90 : -90), distance: abs(offset))
}

@MainActor
func makeEngine(
    _ fixture: RouteFixture,
    provider: any RouteProvider = FakeRouteProvider(),
    clock: TestClock = TestClock(),
    configuration: GuidanceConfiguration = .standard
) -> GuidanceEngine {
    GuidanceEngine(
        route: fixture.route,
        destination: fixture.destination.coordinate,
        routeProvider: provider,
        configuration: configuration,
        now: { clock.date }
    )
}

// Feeds a replay through the engine, waiting for each reroute and following it like a rider would.
@MainActor
func ride(_ engine: GuidanceEngine, replay: inout RouteReplay, clock: TestClock, limit: Int = 2000, onSample: (Int, inout RouteReplay) -> Void = { _, _ in }) async {
    var count = 0
    while count < limit, let next = replay.nextSample() {
        onSample(count, &replay)
        clock.date = next.timestamp
        engine.ingest(next)
        if let task = engine.rerouteTask {
            await task.value
            if engine.state.routeID != replay.route.id {
                replay.follow(engine.route)
            }
        }
        if engine.state.status == .arrived {
            return
        }
        count += 1
    }
}
