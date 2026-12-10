import Foundation
import RideActivity

public enum WatchCue: Hashable, Sendable, CaseIterable {
    public enum Direction: String, TolerantEnum, CaseIterable {
        case left
        case right
        case neutral

        public static let fallback = Direction.neutral

        public init(arrow: RideActivityArrow?) {
            switch arrow {
            case .slightLeft, .left, .sharpLeft: self = .left
            case .slightRight, .right, .sharpRight: self = .right
            case .straight, .uTurn, .arrive, .roundabout, nil: self = .neutral
            }
        }
    }

    case approachingTurn(Direction)
    case turnNow(Direction)
    case disconnected
    case arrived
    case offRoute

    public static var allCases: [WatchCue] {
        Direction.allCases.map(WatchCue.approachingTurn)
            + Direction.allCases.map(WatchCue.turnNow)
            + [.disconnected, .offRoute, .arrived]
    }

    public var title: String {
        switch self {
        case .approachingTurn(let direction): "Approaching \(direction.title) turn"
        case .turnNow(let direction): "\(direction.title.capitalized) turn now"
        case .disconnected: "Bike disconnected"
        case .arrived: "Arrived"
        case .offRoute: "Off route"
        }
    }

    var kind: String {
        switch self {
        case .approachingTurn: "approachingTurn"
        case .turnNow: "turnNow"
        case .disconnected: "disconnected"
        case .arrived: "arrived"
        case .offRoute: "offRoute"
        }
    }

    var direction: Direction? {
        switch self {
        case .approachingTurn(let direction), .turnNow(let direction): direction
        case .disconnected, .arrived, .offRoute: nil
        }
    }

    init?(kind: String, direction: Direction?) {
        switch kind {
        case "approachingTurn": self = .approachingTurn(direction ?? .neutral)
        case "turnNow": self = .turnNow(direction ?? .neutral)
        case "disconnected": self = .disconnected
        case "arrived": self = .arrived
        case "offRoute": self = .offRoute
        default: return nil
        }
    }
}

extension WatchCue.Direction {
    var title: String {
        switch self {
        case .left: "left"
        case .right: "right"
        case .neutral: "neutral"
        }
    }
}

public struct WatchCueMessage: Codable, Hashable, Sendable {
    // A haptic that arrives later than this is played too late to help, so the Watch drops it.
    public static let maxAge: TimeInterval = 3

    public var version: Int
    public var cue: WatchCue
    public var sentAt: Date
    // Why the link ended, for disconnected cues, so ignition-off timeouts can be told apart later.
    public var cause: String?
    // Sent from the Developer screen: played even with no ride or workout running.
    public var isTest: Bool

    public init(cue: WatchCue, sentAt: Date = .now, cause: String? = nil, isTest: Bool = false, version: Int = WatchState.currentVersion) {
        self.version = version
        self.cue = cue
        self.sentAt = sentAt
        self.cause = cause
        self.isTest = isTest
    }

    public func isStale(at now: Date) -> Bool {
        now.timeIntervalSince(sentAt) > Self.maxAge || sentAt.timeIntervalSince(now) > Self.maxAge
    }

    private enum CodingKeys: String, CodingKey {
        case version, kind, direction, sentAt, cause, isTest
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        let kind = try container.decode(String.self, forKey: .kind)
        let direction = try container.decodeIfPresent(WatchCue.Direction.self, forKey: .direction)
        guard let cue = WatchCue(kind: kind, direction: direction) else {
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "Unknown cue")
        }
        self.cue = cue
        sentAt = try container.decode(Date.self, forKey: .sentAt)
        cause = try container.decodeIfPresent(String.self, forKey: .cause)
        isTest = try container.decodeIfPresent(Bool.self, forKey: .isTest) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(cue.kind, forKey: .kind)
        try container.encodeIfPresent(cue.direction, forKey: .direction)
        try container.encode(sentAt, forKey: .sentAt)
        try container.encodeIfPresent(cause, forKey: .cause)
        if isTest {
            try container.encode(isTest, forKey: .isTest)
        }
    }
}
