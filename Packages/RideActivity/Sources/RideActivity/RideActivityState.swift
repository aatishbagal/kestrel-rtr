import Foundation

// Live speed, RPM and gear are left out on purpose: they change too fast for a Live Activity.
public struct RideActivityState: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, Hashable, Sendable {
        case riding
        case navigating
    }

    public struct Navigation: Codable, Hashable, Sendable {
        public enum Status: String, Codable, Hashable, Sendable {
            case onRoute
            case offRoute
            case rerouting
            case rerouteFailed
            case arrived

            public var title: String? {
                switch self {
                case .onRoute: nil
                case .offRoute: "Off route"
                case .rerouting: "Rerouting"
                case .rerouteFailed: "Reroute failed"
                case .arrived: "Arrived"
                }
            }
        }

        public var arrow: RideActivityArrow
        // The route step index, so a new maneuver is noticed even when its arrow and street repeat.
        public var maneuverIndex: Int
        public var distanceToManeuver: Double
        public var street: String?
        public var arrival: Date
        public var remainingDistance: Double
        public var status: Status

        public init(
            arrow: RideActivityArrow,
            maneuverIndex: Int,
            distanceToManeuver: Double,
            street: String?,
            arrival: Date,
            remainingDistance: Double,
            status: Status
        ) {
            self.arrow = arrow
            self.maneuverIndex = maneuverIndex
            self.distanceToManeuver = distanceToManeuver
            self.street = street.map(RideActivityState.clipped)
            self.arrival = arrival
            self.remainingDistance = remainingDistance
            self.status = status
        }
    }

    public struct Summary: Codable, Hashable, Sendable {
        public var distance: String
        public var duration: String
        public var rideID: UUID?

        public init(distance: String, duration: String, rideID: UUID?) {
            self.distance = distance
            self.duration = duration
            self.rideID = rideID
        }
    }

    public enum PendingEnd: String, Codable, Hashable, Sendable {
        case ride
        case shortRide
        case navigation
    }

    public static let maxStreetLength = 60
    // ActivityKit allows 4 KB for the attributes and the state together.
    public static let encodedSizeBudget = 1024

    public var mode: Mode
    public var connection: String
    public var isConnected: Bool
    public var distance: Double
    public var topSpeed: Double?
    public var timerStart: Date
    public var navigation: Navigation?
    public var summary: Summary?
    public var pendingEnd: PendingEnd?
    // The owner's name for the bike. Nil in an activity started by a version without it.
    public var bikeName: String?

    public init(
        mode: Mode = .riding,
        connection: String,
        isConnected: Bool,
        distance: Double,
        topSpeed: Double?,
        timerStart: Date,
        navigation: Navigation? = nil,
        summary: Summary? = nil,
        pendingEnd: PendingEnd? = nil,
        bikeName: String? = nil
    ) {
        self.mode = mode
        self.connection = connection
        self.isConnected = isConnected
        self.distance = distance
        self.topSpeed = topSpeed
        self.timerStart = timerStart
        self.navigation = navigation
        self.summary = summary
        self.pendingEnd = pendingEnd
        self.bikeName = bikeName
    }

    public var isEnded: Bool {
        summary != nil
    }

    public var isNavigating: Bool {
        mode == .navigating && navigation != nil && !isEnded
    }

    static func clipped(_ street: String) -> String {
        guard street.count > maxStreetLength else { return street }
        return String(street.prefix(maxStreetLength - 1)) + "…"
    }
}
