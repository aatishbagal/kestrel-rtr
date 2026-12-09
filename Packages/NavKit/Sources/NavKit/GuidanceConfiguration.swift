import Foundation

// Every guidance threshold lives here. Distances are metres, speeds metres per second, angles degrees.
public struct GuidanceConfiguration: Hashable, Sendable {
    // Sample filtering
    public var maximumHorizontalAccuracy = 50.0

    // Snapping
    public var snapBacktrackDistance = 30.0
    public var snapLookaheadMinimum = 200.0
    public var maximumPlausibleSpeed = 70.0
    public var snapTieTolerance = 5.0
    public var headingReliableSpeed = 2.0
    public var headingMismatchAngle = 100.0
    public var headingMismatchPenalty = 30.0

    // Off route
    public var offRouteBaseDistance = 40.0
    public var offRouteSampleCount = 3
    public var stationarySpeed = 1.0

    // Maneuver classification
    public var bearingSampleDistance = 30.0
    public var minimumBearingSampleDistance = 5.0
    public var continueMaximumAngle = 20.0
    public var slightMaximumAngle = 60.0
    public var turnMaximumAngle = 120.0
    public var sharpMaximumAngle = 165.0
    public var stepLocateSlack = 50.0
    public var followingManeuverWindow = 300.0

    // Events
    public var announcementDistances = [500.0, 200.0, 50.0]
    public var maneuverNowDistance = 15.0
    public var passedManeuverMargin = 15.0
    public var referenceSpeed = 40 / 3.6
    public var minimumSpeedScale = 0.5
    public var maximumSpeedScale = 2.0
    public var arrivalDistance = 30.0
    public var duplicateManeuverRadius = 25.0

    // Rerouting
    public var minimumRerouteInterval: TimeInterval = 15
    public var rerouteBackoffCap: TimeInterval = 120
    public var throttledBackoffMinimum: TimeInterval = 60
    public var rerouteFailuresBeforeFailed = 3

    public init() {}

    public static let standard = GuidanceConfiguration()

    public func speedScale(for speed: Double?) -> Double {
        guard let speed, referenceSpeed > 0 else { return 1 }
        return min(max(speed / referenceSpeed, minimumSpeedScale), maximumSpeedScale)
    }

    public func offRouteDistance(accuracy: Double) -> Double {
        offRouteBaseDistance + max(accuracy, 0)
    }

    public func rerouteBackoff(afterFailures failures: Int, error: RouteError) -> TimeInterval {
        let exponent = Double(max(failures - 1, 0))
        let backoff = min(minimumRerouteInterval * pow(2, exponent), rerouteBackoffCap)
        return error == .throttled ? max(backoff, throttledBackoffMinimum) : backoff
    }
}
