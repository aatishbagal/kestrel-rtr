import Foundation

public struct LocationSample: Hashable, Sendable {
    public var coordinate: GeoCoordinate
    public var horizontalAccuracy: Double
    public var speed: Double?
    public var course: Double?
    public var timestamp: Date

    public init(coordinate: GeoCoordinate, horizontalAccuracy: Double, speed: Double? = nil, course: Double? = nil, timestamp: Date) {
        self.coordinate = coordinate
        self.horizontalAccuracy = horizontalAccuracy
        self.speed = speed
        self.course = course
        self.timestamp = timestamp
    }
}
