import Foundation

public struct GuidanceEvent: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case approachingManeuver(Maneuver, announcementDistance: Double, distance: Double)
        case maneuverNow(Maneuver)
        case passedManeuver(Maneuver)
        case offRoute
        case rerouting
        case rerouted
        case rerouteFailed(RouteError)
        case arrived
    }

    public var kind: Kind
    public var date: Date

    public init(_ kind: Kind, date: Date) {
        self.kind = kind
        self.date = date
    }
}
