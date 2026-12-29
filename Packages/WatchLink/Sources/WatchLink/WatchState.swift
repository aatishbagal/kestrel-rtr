import Foundation
import RideActivity

// Display values only: the Watch never receives coordinates.
public struct WatchState: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    public static let encodedSizeBudget = 1024
    public static let maxStreetLength = RideActivityState.maxStreetLength
    public static let maxInstructionLength = 120
    public static let neutralGear = 0

    public enum Mode: String, TolerantEnum, CaseIterable {
        case idle
        case riding
        case navigating
        case ended

        public static let fallback = Mode.idle

        public var isRideActive: Bool {
            self == .riding || self == .navigating
        }
    }

    public enum BikeLink: String, TolerantEnum, CaseIterable {
        case connected
        case connecting
        case disconnected

        public static let fallback = BikeLink.disconnected
    }

    public enum RouteStatus: String, TolerantEnum, CaseIterable {
        case onRoute
        case offRoute
        case rerouting
        case rerouteFailed
        case arrived

        public static let fallback = RouteStatus.onRoute
    }

    public struct Navigation: Codable, Hashable, Sendable {
        // Nil when the phone sends an arrow this Watch does not know; the page then shows no arrow.
        public var arrow: RideActivityArrow?
        // The route step index, so a new maneuver is noticed even when its arrow and street repeat.
        public var maneuverID: Int
        public var distanceToManeuver: Double
        public var street: String?
        // The phone's own spoken-style phrase, such as "Turn left onto the street".
        public var instruction: String?
        public var arrival: Date
        public var remainingDistance: Double
        public var status: RouteStatus

        public init(
            arrow: RideActivityArrow?,
            maneuverID: Int,
            distanceToManeuver: Double,
            street: String?,
            instruction: String?,
            arrival: Date,
            remainingDistance: Double,
            status: RouteStatus
        ) {
            self.arrow = arrow
            self.maneuverID = maneuverID
            self.distanceToManeuver = distanceToManeuver
            self.street = street.map { WatchState.clipped($0, to: WatchState.maxStreetLength) }
            self.instruction = instruction.map { WatchState.clipped($0, to: WatchState.maxInstructionLength) }
            self.arrival = arrival
            self.remainingDistance = remainingDistance
            self.status = status
        }

        private enum CodingKeys: String, CodingKey {
            case arrow, maneuverID, distanceToManeuver, street, instruction, arrival, remainingDistance, status
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            arrow = try container.decodeIfPresent(String.self, forKey: .arrow).flatMap(RideActivityArrow.init(rawValue:))
            maneuverID = try container.decode(Int.self, forKey: .maneuverID)
            distanceToManeuver = try container.decode(Double.self, forKey: .distanceToManeuver)
            street = try container.decodeIfPresent(String.self, forKey: .street)
            instruction = try container.decodeIfPresent(String.self, forKey: .instruction)
            arrival = try container.decode(Date.self, forKey: .arrival)
            remainingDistance = try container.decode(Double.self, forKey: .remainingDistance)
            status = try container.decodeIfPresent(RouteStatus.self, forKey: .status) ?? .fallback
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(arrow?.rawValue, forKey: .arrow)
            try container.encode(maneuverID, forKey: .maneuverID)
            try container.encode(distanceToManeuver.rounded(), forKey: .distanceToManeuver)
            try container.encodeIfPresent(street, forKey: .street)
            try container.encodeIfPresent(instruction, forKey: .instruction)
            try container.encode(arrival, forKey: .arrival)
            try container.encode(remainingDistance.rounded(), forKey: .remainingDistance)
            try container.encode(status, forKey: .status)
        }
    }

    public var version: Int
    // Increases with every state the phone publishes, so the Watch can ignore an older one that arrives late.
    public var sequence: Int
    public var sentAt: Date
    public var mode: Mode
    public var bike: BikeLink
    public var speedKmh: Int?
    // Nil when the bike has not reported a gear; neutralGear for neutral.
    public var gear: Int?
    public var rpm: Int?
    public var rideStart: Date?
    public var navigation: Navigation?
    public var cuesEnabled: Bool
    public var theme: Theme
    public var typeface: DisplayTypeface

    public init(
        version: Int = WatchState.currentVersion,
        sequence: Int = 0,
        sentAt: Date = .now,
        mode: Mode,
        bike: BikeLink = .disconnected,
        speedKmh: Int? = nil,
        gear: Int? = nil,
        rpm: Int? = nil,
        rideStart: Date? = nil,
        navigation: Navigation? = nil,
        cuesEnabled: Bool = true,
        theme: Theme = .red,
        typeface: DisplayTypeface = .system
    ) {
        self.version = version
        self.sequence = sequence
        self.sentAt = sentAt
        self.mode = mode
        self.bike = bike
        self.speedKmh = speedKmh
        self.gear = gear
        self.rpm = rpm
        self.rideStart = rideStart
        self.navigation = navigation
        self.cuesEnabled = cuesEnabled
        self.theme = theme
        self.typeface = typeface
    }

    public static let idle = WatchState(mode: .idle)

    private enum CodingKeys: String, CodingKey {
        case version, sequence, sentAt, mode, bike, speedKmh, gear, rpm, rideStart, navigation, cuesEnabled, theme, typeface
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        sequence = try container.decodeIfPresent(Int.self, forKey: .sequence) ?? 0
        sentAt = try container.decodeIfPresent(Date.self, forKey: .sentAt) ?? .distantPast
        mode = try container.decode(Mode.self, forKey: .mode)
        bike = try container.decodeIfPresent(BikeLink.self, forKey: .bike) ?? .fallback
        speedKmh = try container.decodeIfPresent(Int.self, forKey: .speedKmh)
        gear = try container.decodeIfPresent(Int.self, forKey: .gear)
        rpm = try container.decodeIfPresent(Int.self, forKey: .rpm)
        rideStart = try container.decodeIfPresent(Date.self, forKey: .rideStart)
        navigation = try? container.decodeIfPresent(Navigation.self, forKey: .navigation)
        cuesEnabled = try container.decodeIfPresent(Bool.self, forKey: .cuesEnabled) ?? true
        theme = try container.decodeIfPresent(Theme.self, forKey: .theme) ?? .red
        typeface = try container.decodeIfPresent(DisplayTypeface.self, forKey: .typeface) ?? .system
    }

    // Whether moving from this state to the next one changes what the Watch must keep if it misses live messages.
    public func differsInContext(from other: WatchState) -> Bool {
        mode != other.mode
            || bike != other.bike
            || rideStart != other.rideStart
            || cuesEnabled != other.cuesEnabled
            || theme != other.theme
            || typeface != other.typeface
            || navigation?.maneuverID != other.navigation?.maneuverID
            || navigation?.status != other.navigation?.status
            || navigation?.arrow != other.navigation?.arrow
            || navigation?.street != other.navigation?.street
            || (navigation == nil) != (other.navigation == nil)
    }

    // Whether only the live values (speed, gear, rpm, distances) differ.
    public func differsInDisplay(from other: WatchState) -> Bool {
        var a = self
        var b = other
        a.sequence = 0
        b.sequence = 0
        a.sentAt = .distantPast
        b.sentAt = .distantPast
        return a != b
    }

    static func clipped(_ text: String, to length: Int) -> String {
        guard text.count > length else { return text }
        return String(text.prefix(length - 1)) + "…"
    }
}
