import CoreLocation
import Foundation

public struct GeoCoordinate: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    public var locationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    public func distance(to other: GeoCoordinate) -> Double {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }
}

public struct RouteStep: Hashable, Sendable {
    public var instructions: String
    public var distance: Double
    public var coordinate: GeoCoordinate
    public var streetName: String?

    public init(instructions: String, distance: Double, coordinate: GeoCoordinate, streetName: String? = nil) {
        self.instructions = instructions
        self.distance = distance
        self.coordinate = coordinate
        self.streetName = streetName
    }
}

public struct Route: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var coordinates: [GeoCoordinate]
    public var distance: Double
    public var expectedTravelTime: TimeInterval
    public var steps: [RouteStep]
    public var hasTolls: Bool
    public var hasHighways: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        coordinates: [GeoCoordinate],
        distance: Double,
        expectedTravelTime: TimeInterval,
        steps: [RouteStep],
        hasTolls: Bool = false,
        hasHighways: Bool = false
    ) {
        self.id = id
        self.name = name
        self.coordinates = coordinates
        self.distance = distance
        self.expectedTravelTime = expectedTravelTime
        self.steps = steps
        self.hasTolls = hasTolls
        self.hasHighways = hasHighways
    }

    public func arrivalDate(departingAt date: Date) -> Date {
        date.addingTimeInterval(expectedTravelTime)
    }
}
