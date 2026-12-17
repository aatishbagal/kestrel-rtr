import Foundation

public enum GeoMath {
    public static let earthRadius = 6_371_008.8

    public static func distance(_ from: GeoCoordinate, _ to: GeoCoordinate) -> Double {
        let latitude1 = radians(from.latitude)
        let latitude2 = radians(to.latitude)
        let deltaLatitude = latitude2 - latitude1
        let deltaLongitude = radians(to.longitude - from.longitude)
        let a = sin(deltaLatitude / 2) * sin(deltaLatitude / 2)
            + cos(latitude1) * cos(latitude2) * sin(deltaLongitude / 2) * sin(deltaLongitude / 2)
        return 2 * earthRadius * atan2(sqrt(a), sqrt(max(1 - a, 0)))
    }

    public static func bearing(_ from: GeoCoordinate, _ to: GeoCoordinate) -> Double {
        let latitude1 = radians(from.latitude)
        let latitude2 = radians(to.latitude)
        let deltaLongitude = radians(to.longitude - from.longitude)
        let y = sin(deltaLongitude) * cos(latitude2)
        let x = cos(latitude1) * sin(latitude2) - sin(latitude1) * cos(latitude2) * cos(deltaLongitude)
        return normalizedBearing(degrees(atan2(y, x)))
    }

    public static func destination(from origin: GeoCoordinate, bearing: Double, distance: Double) -> GeoCoordinate {
        let angular = distance / earthRadius
        let heading = radians(bearing)
        let latitude1 = radians(origin.latitude)
        let longitude1 = radians(origin.longitude)
        let latitude2 = asin(sin(latitude1) * cos(angular) + cos(latitude1) * sin(angular) * cos(heading))
        let longitude2 = longitude1 + atan2(
            sin(heading) * sin(angular) * cos(latitude1),
            cos(angular) - sin(latitude1) * sin(latitude2)
        )
        return GeoCoordinate(latitude: degrees(latitude2), longitude: degrees(longitude2))
    }

    public static func headingChange(from: Double, to: Double) -> Double {
        var change = (to - from).truncatingRemainder(dividingBy: 360)
        if change <= -180 {
            change += 360
        } else if change > 180 {
            change -= 360
        }
        return change
    }

    public static func normalizedBearing(_ bearing: Double) -> Double {
        let normalized = bearing.truncatingRemainder(dividingBy: 360)
        return normalized < 0 ? normalized + 360 : normalized
    }

    static func radians(_ degrees: Double) -> Double {
        degrees * .pi / 180
    }

    static func degrees(_ radians: Double) -> Double {
        radians * 180 / .pi
    }
}

public struct RouteGeometry: Hashable, Sendable {
    public struct Projection: Hashable, Sendable {
        public var coordinate: GeoCoordinate
        public var distanceAlong: Double
        public var distanceFromRoute: Double
        public var segmentIndex: Int
        public var segmentBearing: Double
    }

    public let coordinates: [GeoCoordinate]
    public let cumulativeDistances: [Double]

    public init(coordinates: [GeoCoordinate]) {
        self.coordinates = coordinates
        var cumulative: [Double] = []
        cumulative.reserveCapacity(coordinates.count)
        var total = 0.0
        for (index, coordinate) in coordinates.enumerated() {
            if index > 0 {
                total += GeoMath.distance(coordinates[index - 1], coordinate)
            }
            cumulative.append(total)
        }
        cumulativeDistances = cumulative
    }

    public var length: Double {
        cumulativeDistances.last ?? 0
    }

    public func coordinate(atDistance distance: Double) -> GeoCoordinate? {
        guard let first = coordinates.first else { return nil }
        guard coordinates.count > 1 else { return first }
        let index = segmentIndex(atDistance: distance)
        let start = coordinates[index]
        let end = coordinates[index + 1]
        let segmentLength = cumulativeDistances[index + 1] - cumulativeDistances[index]
        guard segmentLength > 0 else { return start }
        let fraction = min(max((distance - cumulativeDistances[index]) / segmentLength, 0), 1)
        return GeoCoordinate(
            latitude: start.latitude + (end.latitude - start.latitude) * fraction,
            longitude: start.longitude + (end.longitude - start.longitude) * fraction
        )
    }

    public func bearing(atDistance distance: Double) -> Double? {
        guard coordinates.count > 1 else { return nil }
        var index = segmentIndex(atDistance: distance)
        while index < coordinates.count - 2, cumulativeDistances[index + 1] - cumulativeDistances[index] <= 0 {
            index += 1
        }
        return GeoMath.bearing(coordinates[index], coordinates[index + 1])
    }

    public func bearing(from start: Double, to end: Double) -> Double? {
        guard let from = coordinate(atDistance: start), let to = coordinate(atDistance: end), end > start else { return nil }
        return GeoMath.bearing(from, to)
    }

    // The segment that holds the distance; a distance on a shared vertex belongs to the segment after it.
    public func segmentIndex(atDistance distance: Double) -> Int {
        guard coordinates.count > 1 else { return 0 }
        var low = 0
        var high = coordinates.count - 2
        while low < high {
            let middle = (low + high + 1) / 2
            if cumulativeDistances[middle] <= distance {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return low
    }

    public func projections(of coordinate: GeoCoordinate, within range: ClosedRange<Double>? = nil) -> [Projection] {
        guard let first = coordinates.first else { return [] }
        guard coordinates.count > 1 else {
            return [Projection(coordinate: first, distanceAlong: 0, distanceFromRoute: GeoMath.distance(coordinate, first), segmentIndex: 0, segmentBearing: 0)]
        }
        let lower = range?.lowerBound ?? 0
        let upper = range?.upperBound ?? length
        var projections: [Projection] = []
        var index = segmentIndex(atDistance: max(lower, 0))
        while index < coordinates.count - 1, cumulativeDistances[index] <= upper {
            if let projection = project(coordinate, ontoSegment: index) {
                projections.append(projection)
            }
            index += 1
        }
        return projections
    }

    func project(_ coordinate: GeoCoordinate, ontoSegment index: Int) -> Projection? {
        let start = coordinates[index]
        let end = coordinates[index + 1]
        let segmentLength = cumulativeDistances[index + 1] - cumulativeDistances[index]
        guard segmentLength > 0 else { return nil }
        let metresPerDegreeLatitude = GeoMath.earthRadius * .pi / 180
        let metresPerDegreeLongitude = metresPerDegreeLatitude * cos(GeoMath.radians(start.latitude))
        let segmentX = (end.longitude - start.longitude) * metresPerDegreeLongitude
        let segmentY = (end.latitude - start.latitude) * metresPerDegreeLatitude
        let pointX = (coordinate.longitude - start.longitude) * metresPerDegreeLongitude
        let pointY = (coordinate.latitude - start.latitude) * metresPerDegreeLatitude
        let squaredLength = segmentX * segmentX + segmentY * segmentY
        let fraction = squaredLength > 0 ? min(max((pointX * segmentX + pointY * segmentY) / squaredLength, 0), 1) : 0
        let offsetX = pointX - fraction * segmentX
        let offsetY = pointY - fraction * segmentY
        return Projection(
            coordinate: GeoCoordinate(
                latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                longitude: start.longitude + (end.longitude - start.longitude) * fraction
            ),
            distanceAlong: cumulativeDistances[index] + fraction * segmentLength,
            distanceFromRoute: (offsetX * offsetX + offsetY * offsetY).squareRoot(),
            segmentIndex: index,
            segmentBearing: GeoMath.normalizedBearing(GeoMath.degrees(atan2(segmentX, segmentY)))
        )
    }
}
