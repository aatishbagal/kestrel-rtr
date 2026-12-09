import Foundation

public struct RouteFixture: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var summary: String
    public var route: Route
    public var destination: NavigationDestination
}

// Synthetic routes built from metre offsets around a made-up origin: no network, no real addresses.
public enum RouteFixtures {
    public enum Piece: Hashable, Sendable {
        case straight(bearing: Double, length: Double)
        case arc(startBearing: Double, radius: Double, sweep: Double)

        var length: Double {
            switch self {
            case .straight(_, let length): length
            case .arc(_, let radius, let sweep): radius * abs(sweep) * .pi / 180
            }
        }
    }

    public struct Leg: Hashable, Sendable {
        public var instruction: String
        public var streetName: String
        public var pieces: [Piece]

        public init(_ instruction: String, streetName: String, pieces: [Piece]) {
            self.instruction = instruction
            self.streetName = streetName
            self.pieces = pieces
        }
    }

    public static let origin = GeoCoordinate(latitude: 30, longitude: 0)
    public static let pointSpacing = 25.0
    public static let arcStepDegrees = 15.0
    public static let expectedSpeed = 10.0

    public static let oneRightTurn = make(
        id: "oneRightTurn",
        name: "One right turn",
        summary: "1.2 km north, right, 800 m east",
        legs: [
            Leg("Head north on Fixture Road", streetName: "Fixture Road", pieces: [.straight(bearing: 0, length: 1200)]),
            Leg("Turn right onto East Lane", streetName: "East Lane", pieces: [.straight(bearing: 90, length: 800)]),
        ]
    )

    public static let sharpLeftAndUTurn = make(
        id: "sharpLeftAndUTurn",
        name: "Sharp left and U-turn",
        summary: "900 m east, sharp left, 700 m, U-turn, 400 m back",
        legs: [
            Leg("Head east on Fixture Road", streetName: "Fixture Road", pieces: [.straight(bearing: 90, length: 900)]),
            Leg("Turn sharp left onto Hairpin Road", streetName: "Hairpin Road", pieces: [.straight(bearing: 310, length: 700)]),
            Leg("Make a U-turn on Hairpin Road", streetName: "Hairpin Road", pieces: [.straight(bearing: 130, length: 400)]),
        ]
    )

    public static let roundabout = make(
        id: "roundabout",
        name: "Roundabout",
        summary: "800 m north, roundabout second exit, 700 m north",
        legs: [
            Leg("Head north on Fixture Road", streetName: "Fixture Road", pieces: [.straight(bearing: 0, length: 800)]),
            Leg(
                "At the roundabout, take the second exit onto Circle Road",
                streetName: "Circle Road",
                pieces: [.arc(startBearing: 270, radius: 25, sweep: 180), .straight(bearing: 0, length: 700)]
            ),
        ]
    )

    public static let shortThenLong = make(
        id: "shortThenLong",
        name: "Short step then long",
        summary: "600 m north, right, 40 m, left, 1.5 km north",
        legs: [
            Leg("Head north on Fixture Road", streetName: "Fixture Road", pieces: [.straight(bearing: 0, length: 600)]),
            Leg("Turn right onto Link Lane", streetName: "Link Lane", pieces: [.straight(bearing: 90, length: 40)]),
            Leg("Turn left onto Long Road", streetName: "Long Road", pieces: [.straight(bearing: 0, length: 1500)]),
        ]
    )

    public static let all = [oneRightTurn, sharpLeftAndUTurn, roundabout, shortThenLong]

    public static func make(id: String, name: String, summary: String, from start: GeoCoordinate = origin, legs: [Leg]) -> RouteFixture {
        var coordinates = [start]
        var steps: [RouteStep] = []
        var position = start
        for leg in legs {
            let legStart = position
            for piece in leg.pieces {
                let points = points(for: piece, from: position)
                coordinates.append(contentsOf: points)
                position = points.last ?? position
            }
            steps.append(RouteStep(
                instructions: leg.instruction,
                distance: leg.pieces.reduce(0) { $0 + $1.length },
                coordinate: legStart,
                streetName: leg.streetName
            ))
        }
        steps.append(RouteStep(instructions: "Arrive at the destination", distance: 0, coordinate: position))
        let distance = steps.reduce(0) { $0 + $1.distance }
        let route = Route(
            name: name,
            coordinates: coordinates,
            distance: distance,
            expectedTravelTime: distance / expectedSpeed,
            steps: steps
        )
        return RouteFixture(
            id: id,
            name: name,
            summary: summary,
            route: route,
            destination: NavigationDestination(name: name, coordinate: position)
        )
    }

    static func points(for piece: Piece, from start: GeoCoordinate) -> [GeoCoordinate] {
        switch piece {
        case .straight(let bearing, let length):
            let count = max(Int((length / pointSpacing).rounded(.up)), 1)
            return (1...count).map { index in
                GeoMath.destination(from: start, bearing: bearing, distance: length * Double(index) / Double(count))
            }
        case .arc(let startBearing, let radius, let sweep):
            let turnsRight = sweep >= 0
            let center = GeoMath.destination(from: start, bearing: startBearing + (turnsRight ? 90 : -90), distance: radius)
            let startAngle = GeoMath.bearing(center, start)
            let count = max(Int((abs(sweep) / arcStepDegrees).rounded(.up)), 1)
            return (1...count).map { index in
                GeoMath.destination(from: center, bearing: startAngle + sweep * Double(index) / Double(count), distance: radius)
            }
        }
    }
}
