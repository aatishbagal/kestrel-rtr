import Foundation

public struct FakeRouteProvider: RouteProvider {
    public enum Behaviour: Hashable, Sendable {
        case route
        case noRoute
        case offline
        case throttled
        case slow(Duration)
    }

    public static let slowDelay = Duration.seconds(4)

    public var behaviour: Behaviour

    public init(_ behaviour: Behaviour = .route) {
        self.behaviour = behaviour
    }

    public func routes(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions) async throws(RouteError) -> [Route] {
        switch behaviour {
        case .route:
            return [Self.route(from: origin, to: destination, options: options)]
        case .noRoute:
            throw .noRoute
        case .offline:
            throw .offline
        case .throttled:
            throw .throttled
        case .slow(let delay):
            do {
                try await Task.sleep(for: delay)
            } catch {
                throw .cancelled
            }
            return [Self.route(from: origin, to: destination, options: options)]
        }
    }

    public static func route(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions = RouteOptions()) -> Route {
        let deltaLatitude = destination.latitude - origin.latitude
        let deltaLongitude = destination.longitude - origin.longitude
        let outward: Double = deltaLatitude * deltaLongitude >= 0 ? -1 : 1
        let detour = outward * ((options.avoidTolls ? 0.08 : 0) + (options.avoidHighways ? 0.12 : 0))
        func waypoint(_ latitudeShare: Double, _ longitudeShare: Double) -> GeoCoordinate {
            GeoCoordinate(
                latitude: origin.latitude + deltaLatitude * latitudeShare - deltaLongitude * detour,
                longitude: origin.longitude + deltaLongitude * longitudeShare + deltaLatitude * detour
            )
        }
        let turns = [origin, waypoint(0.35, 0.05), waypoint(0.45, 0.6), waypoint(0.85, 0.7), destination]
        let streets = ["Fergusson College Road", "Jangli Maharaj Road", "Shivaji Road", "Bajirao Road"]
        let instructions = [
            "Head north on Fergusson College Road",
            "Turn right onto Jangli Maharaj Road",
            "Turn left onto Shivaji Road",
            "Keep right onto Bajirao Road",
        ]

        var coordinates: [GeoCoordinate] = []
        var steps: [RouteStep] = []
        for index in 0..<(turns.count - 1) {
            let start = turns[index]
            let end = turns[index + 1]
            let points = (0..<10).map { point in
                let share = Double(point) / 10
                return GeoCoordinate(
                    latitude: start.latitude + (end.latitude - start.latitude) * share,
                    longitude: start.longitude + (end.longitude - start.longitude) * share
                )
            }
            coordinates.append(contentsOf: points)
            steps.append(RouteStep(instructions: instructions[index], distance: start.distance(to: end), coordinate: start, streetName: streets[index]))
        }
        coordinates.append(destination)
        steps.append(RouteStep(instructions: "Arrive at the destination", distance: 0, coordinate: destination))

        let distance = steps.reduce(0) { $0 + $1.distance }
        let metresPerSecond = options.avoidHighways ? 7.5 : 9.5
        return Route(
            name: options.avoidHighways ? "Shivaji Road" : "Jangli Maharaj Road",
            coordinates: coordinates,
            distance: distance,
            expectedTravelTime: distance / metresPerSecond,
            steps: steps,
            hasTolls: !options.avoidTolls && distance > 20_000,
            hasHighways: !options.avoidHighways
        )
    }
}
