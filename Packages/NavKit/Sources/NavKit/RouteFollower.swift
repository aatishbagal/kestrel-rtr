import Foundation

public struct RouteFollower: Sendable {
    public enum Outcome: Hashable, Sendable {
        case rejected
        case onRoute(RouteGeometry.Projection)
        case away(distanceFromRoute: Double)
    }

    public let geometry: RouteGeometry
    public let configuration: GuidanceConfiguration
    public private(set) var distanceAlong = 0.0
    public private(set) var snappedCoordinate: GeoCoordinate?
    public private(set) var speed: Double?
    public private(set) var lastTimestamp: Date?
    private var lastProgressTimestamp: Date?

    public init(geometry: RouteGeometry, configuration: GuidanceConfiguration = .standard, lastTimestamp: Date? = nil) {
        self.geometry = geometry
        self.configuration = configuration
        self.lastTimestamp = lastTimestamp
    }

    public var hasProgress: Bool {
        lastProgressTimestamp != nil
    }

    public func accepts(_ sample: LocationSample) -> Bool {
        guard sample.horizontalAccuracy >= 0, sample.horizontalAccuracy <= configuration.maximumHorizontalAccuracy else { return false }
        if let lastTimestamp, sample.timestamp < lastTimestamp {
            return false
        }
        return true
    }

    public mutating func update(with sample: LocationSample) -> Outcome {
        guard accepts(sample) else { return .rejected }
        lastTimestamp = sample.timestamp

        let elapsed = lastProgressTimestamp.map { max(sample.timestamp.timeIntervalSince($0), 0) }
        var candidates = geometry.projections(of: sample.coordinate, within: window(elapsed: elapsed))
        if candidates.isEmpty {
            candidates = geometry.projections(of: sample.coordinate)
        }
        let expectedAlong = elapsed.map { distanceAlong + (speed ?? sample.speed ?? configuration.referenceSpeed) * $0 }
        guard let best = choose(from: candidates, for: sample, expectedAlong: expectedAlong) else {
            return .away(distanceFromRoute: .infinity)
        }
        guard best.distanceFromRoute <= configuration.offRouteDistance(accuracy: sample.horizontalAccuracy) else {
            if let reported = sample.speed {
                speed = reported
            }
            return .away(distanceFromRoute: best.distanceFromRoute)
        }

        let along = max(distanceAlong, best.distanceAlong)
        if let reported = sample.speed {
            speed = reported
        } else if let elapsed, elapsed > 0 {
            speed = (along - distanceAlong) / elapsed
        }
        snappedCoordinate = along == best.distanceAlong ? best.coordinate : geometry.coordinate(atDistance: along)
        distanceAlong = along
        lastProgressTimestamp = sample.timestamp
        return .onRoute(best)
    }

    private func window(elapsed: TimeInterval?) -> ClosedRange<Double>? {
        guard let elapsed else { return nil }
        let lower = max(distanceAlong - configuration.snapBacktrackDistance, 0)
        let upper = distanceAlong + max(configuration.snapLookaheadMinimum, configuration.maximumPlausibleSpeed * elapsed)
        return lower...max(upper, lower)
    }

    private func choose(from candidates: [RouteGeometry.Projection], for sample: LocationSample, expectedAlong: Double?) -> RouteGeometry.Projection? {
        let scored = candidates.map { ($0, $0.distanceFromRoute + headingPenalty(for: $0, sample: sample)) }
        guard let bestCost = scored.map(\.1).min() else { return nil }
        let close = scored.filter { $0.1 <= bestCost + configuration.snapTieTolerance }.map(\.0)
        if let expectedAlong {
            return close.min { abs($0.distanceAlong - expectedAlong) < abs($1.distanceAlong - expectedAlong) }
        }
        return close.min { $0.distanceAlong < $1.distanceAlong }
    }

    private func headingPenalty(for projection: RouteGeometry.Projection, sample: LocationSample) -> Double {
        guard let course = sample.course, let speed = sample.speed, speed >= configuration.headingReliableSpeed else { return 0 }
        let mismatch = abs(GeoMath.headingChange(from: projection.segmentBearing, to: course))
        return mismatch > configuration.headingMismatchAngle ? configuration.headingMismatchPenalty : 0
    }
}
