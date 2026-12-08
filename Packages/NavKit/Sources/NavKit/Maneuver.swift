import Foundation

public enum ManeuverType: String, CaseIterable, Hashable, Sendable {
    case depart
    case `continue`
    case slightRight
    case right
    case sharpRight
    case slightLeft
    case left
    case sharpLeft
    case uTurn
    case arrive

    public var arrow: GuidanceArrow {
        switch self {
        case .depart, .continue: .straight
        case .slightRight: .slightRight
        case .right: .right
        case .sharpRight: .sharpRight
        case .slightLeft: .slightLeft
        case .left: .left
        case .sharpLeft: .sharpLeft
        case .uTurn: .uTurn
        case .arrive: .arrive
        }
    }
}

// Abstract on purpose: cluster pictogram IDs are mapped from this later, once the cluster's set is known.
public enum GuidanceArrow: String, CaseIterable, Hashable, Sendable {
    case straight
    case slightRight
    case right
    case sharpRight
    case slightLeft
    case left
    case sharpLeft
    case uTurn
    case arrive
}

public struct Maneuver: Hashable, Sendable {
    public var stepIndex: Int
    public var type: ManeuverType
    public var instruction: String
    public var streetName: String?
    public var isRoundabout: Bool
    public var coordinate: GeoCoordinate
    public var distanceAlongRoute: Double
    public var headingChange: Double?

    public init(
        stepIndex: Int,
        type: ManeuverType,
        instruction: String,
        streetName: String? = nil,
        isRoundabout: Bool = false,
        coordinate: GeoCoordinate,
        distanceAlongRoute: Double,
        headingChange: Double? = nil
    ) {
        self.stepIndex = stepIndex
        self.type = type
        self.instruction = instruction
        self.streetName = streetName
        self.isRoundabout = isRoundabout
        self.coordinate = coordinate
        self.distanceAlongRoute = distanceAlongRoute
        self.headingChange = headingChange
    }

    public var arrow: GuidanceArrow {
        type.arrow
    }
}

public enum ManeuverClassifier {
    static let roundaboutWords = ["roundabout", "traffic circle", "rotary"]

    // Positive heading changes turn right (clockwise), negative turn left.
    public static func type(forHeadingChange change: Double, configuration: GuidanceConfiguration = .standard) -> ManeuverType {
        let magnitude = abs(change)
        let isRight = change > 0
        if magnitude < configuration.continueMaximumAngle {
            return .continue
        } else if magnitude < configuration.slightMaximumAngle {
            return isRight ? .slightRight : .slightLeft
        } else if magnitude < configuration.turnMaximumAngle {
            return isRight ? .right : .left
        } else if magnitude < configuration.sharpMaximumAngle {
            return isRight ? .sharpRight : .sharpLeft
        } else {
            return .uTurn
        }
    }

    public static func isRoundabout(_ instruction: String) -> Bool {
        let lowercased = instruction.lowercased()
        return roundaboutWords.contains { lowercased.contains($0) }
    }

    public static func maneuvers(for route: Route, geometry: RouteGeometry, configuration: GuidanceConfiguration = .standard) -> [Maneuver] {
        let length = geometry.length
        let steps = route.steps
        let start = geometry.coordinates.first ?? steps.first?.coordinate ?? GeoCoordinate(latitude: 0, longitude: 0)
        let end = geometry.coordinates.last ?? steps.last?.coordinate ?? start

        var maneuvers = [Maneuver(
            stepIndex: 0,
            type: .depart,
            instruction: steps.first?.instructions ?? "",
            streetName: steps.first?.streetName,
            coordinate: start,
            distanceAlongRoute: 0
        )]
        guard steps.count >= 2 else {
            maneuvers.append(Maneuver(stepIndex: 1, type: .arrive, instruction: "", coordinate: end, distanceAlongRoute: length))
            return maneuvers
        }

        var lowerBound = 0.0
        for index in 1..<(steps.count - 1) {
            let previous = steps[index - 1]
            let expected = lowerBound + previous.distance
            let upperBound = min(length, expected + max(configuration.stepLocateSlack, previous.distance / 2))
            let candidates = geometry.projections(of: steps[index].coordinate, within: lowerBound...max(upperBound, lowerBound))
            let best = candidates.min { lhs, rhs in
                if abs(lhs.distanceFromRoute - rhs.distanceFromRoute) > configuration.snapTieTolerance {
                    return lhs.distanceFromRoute < rhs.distanceFromRoute
                }
                return abs(lhs.distanceAlong - expected) < abs(rhs.distanceAlong - expected)
            }
            let along = min(max(best?.distanceAlong ?? expected, lowerBound), length)
            lowerBound = along
            let step = steps[index]
            maneuvers.append(Maneuver(
                stepIndex: index,
                type: .continue,
                instruction: step.instructions,
                streetName: step.streetName,
                isRoundabout: isRoundabout(step.instructions),
                coordinate: geometry.coordinate(atDistance: along) ?? step.coordinate,
                distanceAlongRoute: along
            ))
        }

        let last = steps[steps.count - 1]
        maneuvers.append(Maneuver(
            stepIndex: steps.count - 1,
            type: .arrive,
            instruction: last.instructions,
            streetName: last.streetName,
            coordinate: end,
            distanceAlongRoute: length
        ))

        for index in 1..<(maneuvers.count - 1) {
            let along = maneuvers[index].distanceAlongRoute
            let gapBefore = along - maneuvers[index - 1].distanceAlongRoute
            let gapAfter = maneuvers[index + 1].distanceAlongRoute - along
            let before = sampleDistance(forGap: gapBefore, configuration: configuration)
            let after = sampleDistance(forGap: gapAfter, configuration: configuration)
            guard
                let incoming = geometry.bearing(from: max(along - before, 0), to: along),
                let outgoing = geometry.bearing(from: along, to: min(along + after, length))
            else { continue }
            let change = GeoMath.headingChange(from: incoming, to: outgoing)
            maneuvers[index].headingChange = change
            maneuvers[index].type = type(forHeadingChange: change, configuration: configuration)
        }
        return maneuvers
    }

    static func sampleDistance(forGap gap: Double, configuration: GuidanceConfiguration) -> Double {
        max(min(configuration.bearingSampleDistance, gap / 2), configuration.minimumBearingSampleDistance)
    }
}
