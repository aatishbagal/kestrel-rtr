import Foundation
import Testing
@testable import NavKit

@Suite("RouteGeometry and RouteFollower")
struct RouteGeometryTests {
    @Test func fixtureLengthsMatchTheirLegs() {
        let expected: [String: Double] = [
            "oneRightTurn": 2000,
            "sharpLeftAndUTurn": 2000,
            "roundabout": 1500 + 25 * .pi,
            "shortThenLong": 2140,
        ]
        for fixture in RouteFixtures.all {
            let geometry = RouteGeometry(coordinates: fixture.route.coordinates)
            #expect(abs(geometry.length - expected[fixture.id]!) < 1, "\(fixture.id)")
        }
    }

    @Test func destinationAndBearingRoundTrip() {
        let start = RouteFixtures.origin
        let end = GeoMath.destination(from: start, bearing: 45, distance: 1000)
        #expect(abs(GeoMath.distance(start, end) - 1000) < 0.01)
        #expect(abs(GeoMath.bearing(start, end) - 45) < 0.01)
        #expect(GeoMath.headingChange(from: 350, to: 10) == 20)
        #expect(GeoMath.headingChange(from: 10, to: 350) == -20)
        #expect(GeoMath.headingChange(from: 0, to: 180) == 180)
    }

    @Test func projectsAnOffsetPointOntoTheRoute() {
        let fixture = RouteFixtures.oneRightTurn
        let geometry = RouteGeometry(coordinates: fixture.route.coordinates)
        let projection = geometry.projections(of: point(on: fixture, at: 500, offset: 20)).min { $0.distanceFromRoute < $1.distanceFromRoute }!
        #expect(abs(projection.distanceAlong - 500) < 0.5)
        #expect(abs(projection.distanceFromRoute - 20) < 0.5)
    }

    @Test func progressNeverGoesBackwards() {
        let fixture = RouteFixtures.oneRightTurn
        var follower = RouteFollower(geometry: RouteGeometry(coordinates: fixture.route.coordinates))
        _ = follower.update(with: sample(point(on: fixture, at: 300), at: 0))
        #expect(abs(follower.distanceAlong - 300) < 0.5)
        _ = follower.update(with: sample(point(on: fixture, at: 290), at: 1))
        #expect(abs(follower.distanceAlong - 300) < 0.5)
        _ = follower.update(with: sample(point(on: fixture, at: 311), at: 2))
        #expect(abs(follower.distanceAlong - 311) < 0.5)
    }

    @Test func rejectsPoorAccuracyAndBackwardsTimestamps() {
        let fixture = RouteFixtures.oneRightTurn
        var follower = RouteFollower(geometry: RouteGeometry(coordinates: fixture.route.coordinates))
        #expect(follower.update(with: sample(point(on: fixture, at: 100), at: 10, accuracy: 51)) == .rejected)
        #expect(follower.update(with: sample(point(on: fixture, at: 100), at: 10, accuracy: -1)) == .rejected)
        #expect(follower.distanceAlong == 0)
        #expect(follower.snappedCoordinate == nil)

        guard case .onRoute = follower.update(with: sample(point(on: fixture, at: 100), at: 10, accuracy: 50)) else {
            Issue.record("A 50 m fix is accepted")
            return
        }
        #expect(follower.update(with: sample(point(on: fixture, at: 150), at: 9)) == .rejected)
        #expect(abs(follower.distanceAlong - 100) < 0.5)
    }

    @Test func offRouteThresholdGrowsWithAccuracy() {
        let fixture = RouteFixtures.oneRightTurn
        var follower = RouteFollower(geometry: RouteGeometry(coordinates: fixture.route.coordinates))
        guard case .away = follower.update(with: sample(point(on: fixture, at: 200, offset: 50), at: 0, accuracy: 5)) else {
            Issue.record("50 m off with 5 m accuracy is away")
            return
        }
        guard case .onRoute = follower.update(with: sample(point(on: fixture, at: 200, offset: 50), at: 1, accuracy: 20)) else {
            Issue.record("50 m off with 20 m accuracy is within 60 m")
            return
        }
    }

    @Test func overlappingUTurnLegsFollowTheDirectionOfTravel() {
        let fixture = RouteFixtures.sharpLeftAndUTurn
        var follower = RouteFollower(geometry: RouteGeometry(coordinates: fixture.route.coordinates))
        let speed = 40 / 3.6
        var along = 1500.0
        var second = 0.0
        while along <= 1700 {
            let geometry = RouteGeometry(coordinates: fixture.route.coordinates)
            _ = follower.update(with: sample(point(on: fixture, at: along), at: second, speed: speed, course: geometry.bearing(atDistance: along)))
            #expect(abs(follower.distanceAlong - along) < 1, "at \(along)")
            along += speed
            second += 1
        }
    }

    @Test func overlappingLegsWithoutCourseUseExpectedProgress() {
        let fixture = RouteFixtures.sharpLeftAndUTurn
        var follower = RouteFollower(geometry: RouteGeometry(coordinates: fixture.route.coordinates))
        let speed = 40 / 3.6
        var along = 1500.0
        var second = 0.0
        while along <= 1700 {
            _ = follower.update(with: sample(point(on: fixture, at: along), at: second, speed: speed, course: nil))
            #expect(abs(follower.distanceAlong - along) < 1, "at \(along)")
            along += speed
            second += 1
        }
    }
}
