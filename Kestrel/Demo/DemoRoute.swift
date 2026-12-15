import Foundation
import NavKit

// A made-up closed loop about 25 km long, drawn over open ocean so that it matches no road and no place.
nonisolated enum DemoRoute {
    static let centre = GeoCoordinate(latitude: -35, longitude: -125)

    private static let radiusMetres = 3_400.0
    private static let pointCount = 720

    static let loop: RouteGeometry = {
        let points = (0..<pointCount).map { index in
            let angle = Double(index) / Double(pointCount) * 2 * .pi
            let wobble = 1 + 0.2 * sin(3 * angle) + 0.08 * sin(7 * angle + 1) + 0.03 * sin(17 * angle)
            return GeoMath.destination(from: centre, bearing: angle * 180 / .pi, distance: radiusMetres * wobble)
        }
        return RouteGeometry(coordinates: points + points.prefix(1))
    }()

    static let start = loop.coordinates[0]

    // Any distance is allowed: the loop goes round again.
    static func position(atDistance distance: Double) -> (coordinate: GeoCoordinate, course: Double) {
        let wrapped = distance.truncatingRemainder(dividingBy: loop.length)
        let along = wrapped < 0 ? wrapped + loop.length : wrapped
        return (loop.coordinate(atDistance: along) ?? start, loop.bearing(atDistance: along) ?? 0)
    }
}
