import Foundation
import Testing
@testable import NavKit

@Suite("Maneuvers")
struct ManeuverTests {
    @Test(arguments: [
        (0.0, ManeuverType.continue),
        (19.9, .continue),
        (-19.9, .continue),
        (20, .slightRight),
        (-20, .slightLeft),
        (59.9, .slightRight),
        (-59.9, .slightLeft),
        (60, .right),
        (-60, .left),
        (119.9, .right),
        (-119.9, .left),
        (120, .sharpRight),
        (-120, .sharpLeft),
        (164.9, .sharpRight),
        (-164.9, .sharpLeft),
        (165, .uTurn),
        (-165, .uTurn),
        (180, .uTurn),
    ])
    func classifiesHeadingChange(change: Double, expected: ManeuverType) {
        #expect(ManeuverClassifier.type(forHeadingChange: change) == expected)
    }

    @Test func mapsEveryTypeToAnArrow() {
        let expected: [ManeuverType: GuidanceArrow] = [
            .depart: .straight,
            .continue: .straight,
            .slightRight: .slightRight,
            .right: .right,
            .sharpRight: .sharpRight,
            .slightLeft: .slightLeft,
            .left: .left,
            .sharpLeft: .sharpLeft,
            .uTurn: .uTurn,
            .arrive: .arrive,
        ]
        #expect(Set(expected.keys) == Set(ManeuverType.allCases))
        for type in ManeuverType.allCases {
            #expect(type.arrow == expected[type])
        }
        #expect(Set(expected.values) == Set(GuidanceArrow.allCases))
    }

    @Test func readsRoundaboutWordingOnly() {
        #expect(ManeuverClassifier.isRoundabout("At the roundabout, take the second exit onto Circle Road"))
        #expect(ManeuverClassifier.isRoundabout("Enter the Traffic Circle"))
        #expect(!ManeuverClassifier.isRoundabout("Keep left onto Link Road"))
        #expect(!ManeuverClassifier.isRoundabout("Turn right onto East Lane"))
    }

    @Test(arguments: [
        ("oneRightTurn", [ManeuverType.depart, .right, .arrive], [0.0, 1200, 2000]),
        ("sharpLeftAndUTurn", [.depart, .sharpLeft, .uTurn, .arrive], [0, 900, 1600, 2000]),
        ("shortThenLong", [.depart, .right, .left, .arrive], [0, 600, 640, 2140]),
    ])
    func infersTypesFromGeometry(id: String, types: [ManeuverType], distances: [Double]) {
        let fixture = RouteFixtures.all.first { $0.id == id }!
        let maneuvers = ManeuverClassifier.maneuvers(for: fixture.route, geometry: RouteGeometry(coordinates: fixture.route.coordinates))
        #expect(maneuvers.map(\.type) == types)
        for (maneuver, distance) in zip(maneuvers, distances) {
            #expect(abs(maneuver.distanceAlongRoute - distance) < 1, "\(id) step \(maneuver.stepIndex)")
        }
        #expect(maneuvers.allSatisfy { !$0.isRoundabout })
    }

    @Test func flagsTheRoundaboutWithoutInventingExits() {
        let fixture = RouteFixtures.roundabout
        let maneuvers = ManeuverClassifier.maneuvers(for: fixture.route, geometry: RouteGeometry(coordinates: fixture.route.coordinates))
        #expect(maneuvers.count == 3)
        #expect(maneuvers[1].isRoundabout)
        #expect(abs(maneuvers[1].distanceAlongRoute - 800) < 1)
        #expect(maneuvers[1].instruction == "At the roundabout, take the second exit onto Circle Road")
        #expect(maneuvers[1].streetName == "Circle Road")
    }

    @Test(arguments: [10.0, 35, 75, 135, 170, -10, -35, -75, -135, -170])
    func classifiesSyntheticTurns(angle: Double) {
        let fixture = RouteFixtures.make(id: "turn", name: "Turn", summary: "", legs: [
            .init("Head north", streetName: "A", pieces: [.straight(bearing: 0, length: 500)]),
            .init("Turn", streetName: "B", pieces: [.straight(bearing: angle, length: 500)]),
        ])
        let maneuvers = ManeuverClassifier.maneuvers(for: fixture.route, geometry: RouteGeometry(coordinates: fixture.route.coordinates))
        #expect(maneuvers[1].type == ManeuverClassifier.type(forHeadingChange: angle))
        #expect(abs((maneuvers[1].headingChange ?? 0) - angle) < 0.5)
    }

    @Test func routesWithoutStepsStillDepartAndArrive() {
        let route = Route(name: "Bare", coordinates: RouteFixtures.oneRightTurn.route.coordinates, distance: 2000, expectedTravelTime: 200, steps: [])
        let maneuvers = ManeuverClassifier.maneuvers(for: route, geometry: RouteGeometry(coordinates: route.coordinates))
        #expect(maneuvers.map(\.type) == [.depart, .arrive])
    }
}
