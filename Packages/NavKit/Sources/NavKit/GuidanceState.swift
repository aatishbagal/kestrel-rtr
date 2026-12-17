import Foundation

public enum RouteStatus: Hashable, Sendable {
    case onRoute
    case offRoute
    case rerouting
    case rerouteFailed
    case arrived
}

public struct UpcomingManeuver: Hashable, Sendable {
    public var maneuver: Maneuver
    public var distance: Double

    public init(maneuver: Maneuver, distance: Double) {
        self.maneuver = maneuver
        self.distance = distance
    }
}

public struct GuidanceState: Hashable, Sendable {
    public var routeID: UUID
    public var status: RouteStatus
    public var snappedCoordinate: GeoCoordinate?
    public var distanceAlongRoute: Double
    public var remainingDistance: Double
    public var remainingTime: TimeInterval
    public var estimatedArrival: Date
    public var currentStepIndex: Int
    public var nextManeuver: UpcomingManeuver?
    public var followingManeuver: UpcomingManeuver?
    public var distanceFromRoute: Double?
    public var speed: Double?
    public var rerouteFailures: Int

    public init(
        routeID: UUID,
        status: RouteStatus,
        snappedCoordinate: GeoCoordinate?,
        distanceAlongRoute: Double,
        remainingDistance: Double,
        remainingTime: TimeInterval,
        estimatedArrival: Date,
        currentStepIndex: Int,
        nextManeuver: UpcomingManeuver?,
        followingManeuver: UpcomingManeuver?,
        distanceFromRoute: Double?,
        speed: Double?,
        rerouteFailures: Int
    ) {
        self.routeID = routeID
        self.status = status
        self.snappedCoordinate = snappedCoordinate
        self.distanceAlongRoute = distanceAlongRoute
        self.remainingDistance = remainingDistance
        self.remainingTime = remainingTime
        self.estimatedArrival = estimatedArrival
        self.currentStepIndex = currentStepIndex
        self.nextManeuver = nextManeuver
        self.followingManeuver = followingManeuver
        self.distanceFromRoute = distanceFromRoute
        self.speed = speed
        self.rerouteFailures = rerouteFailures
    }
}
