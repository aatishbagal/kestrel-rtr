import MapKit
import NavKit
import SwiftUI

// Every camera constant lives here. Distances are metres, speeds metres per second.
enum NavigationCamera {
    static let pitch = 50.0
    static let slowCruiseDistance = 600.0
    static let fastCruiseDistance = 1500.0
    static let slowSpeed = 20 / 3.6
    static let fastSpeed = 90 / 3.6
    static let maneuverDistance = 300.0
    static let zoomInStart = 400.0
    static let zoomInEnd = 60.0
    static let headingLookBehind = 10.0
    static let headingLookAhead = 25.0
    static let followAnimationDuration = 1.0
    static let overviewPadding = 0.2
    static let overviewTimeout = Duration.seconds(6)

    static func cameraDistance(toManeuver maneuverDistance: Double?, speed: Double?) -> Double {
        let speedShare = clampedShare(of: speed ?? 0, from: slowSpeed, to: fastSpeed)
        let cruise = slowCruiseDistance + (fastCruiseDistance - slowCruiseDistance) * speedShare
        guard let maneuverDistance else { return cruise }
        let target = min(Self.maneuverDistance, cruise)
        let approachShare = clampedShare(of: zoomInStart - maneuverDistance, from: 0, to: zoomInStart - zoomInEnd)
        return cruise + (target - cruise) * approachShare
    }

    static func heading(on geometry: RouteGeometry, at along: Double) -> Double? {
        let start = max(along - headingLookBehind, 0)
        let end = min(along + headingLookAhead, geometry.length)
        return geometry.bearing(from: start, to: end) ?? geometry.bearing(atDistance: along)
    }

    static func camera(for state: GuidanceState, on geometry: RouteGeometry) -> MapCamera? {
        guard let center = state.snappedCoordinate else { return nil }
        return MapCamera(
            centerCoordinate: center.locationCoordinate,
            distance: cameraDistance(toManeuver: state.nextManeuver?.distance, speed: state.speed),
            heading: heading(on: geometry, at: state.distanceAlongRoute) ?? 0,
            pitch: pitch
        )
    }

    static func overviewRect(of coordinates: [GeoCoordinate]) -> MKMapRect? {
        let rect = coordinates
            .map { MKMapRect(origin: MKMapPoint($0.locationCoordinate), size: MKMapSize()) }
            .reduce(MKMapRect.null) { $0.union($1) }
        guard !rect.isNull else { return nil }
        return rect.insetBy(dx: -rect.width * overviewPadding, dy: -rect.height * overviewPadding)
    }

    // The travelled part of the route is hidden: the line starts at the rider.
    static func remainingCoordinates(of geometry: RouteGeometry, from along: Double) -> [GeoCoordinate] {
        guard along > 0, let start = geometry.coordinate(atDistance: along) else { return geometry.coordinates }
        let ahead = zip(geometry.coordinates, geometry.cumulativeDistances)
            .filter { $0.1 > along }
            .map(\.0)
        return [start] + ahead
    }

    private static func clampedShare(of value: Double, from lower: Double, to upper: Double) -> Double {
        guard upper > lower else { return value >= upper ? 1 : 0 }
        return min(max((value - lower) / (upper - lower), 0), 1)
    }
}

struct NavigationCameraState: Hashable {
    enum Mode: Hashable {
        case following
        case browsing
        case overview
    }

    private(set) var mode = Mode.following
    private(set) var overviewActivity = 0

    var isFollowing: Bool { mode == .following }
    var showsRecenter: Bool { mode == .browsing }
    var isOverview: Bool { mode == .overview }

    mutating func userMovedMap() {
        switch mode {
        case .following, .browsing:
            mode = .browsing
        case .overview:
            overviewActivity += 1
        }
    }

    mutating func recenter() {
        mode = .following
    }

    mutating func toggleOverview() {
        if mode == .overview {
            mode = .following
        } else {
            mode = .overview
            overviewActivity += 1
        }
    }

    // Only the timer started by the latest overview activity may end it.
    mutating func overviewTimedOut(activity: Int) {
        guard mode == .overview, activity == overviewActivity else { return }
        mode = .following
    }
}
