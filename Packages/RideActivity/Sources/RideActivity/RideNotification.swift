import Foundation

// The text and identity of the "ride recorded" notification. It holds the ride's name, distance and duration
// only: never a location, an address or a place.
public struct RideNotification: Hashable, Sendable {
    public static let threadIdentifier = "rides"

    public let identifier: String
    public let title: String
    public let body: String

    public init(rideID: UUID, name: String, distance: Double, duration: TimeInterval, locale: Locale = .current) {
        identifier = Self.identifier(for: rideID)
        title = "\(name) recorded"
        body = "\(RideActivityFormatting.rideDistance(distance, locale: locale)) in \(Self.durationText(duration, locale: locale))"
    }

    // One identifier per ride, so iOS replaces a second request instead of showing two.
    public static func identifier(for rideID: UUID) -> String {
        "ride.recorded.\(rideID.uuidString)"
    }

    // "31 min", "1 hr, 5 min", or seconds for a ride under a minute.
    static func durationText(_ duration: TimeInterval, locale: Locale = .current) -> String {
        let seconds = Duration.seconds(max(duration, 0).rounded())
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < .seconds(60) ? [.seconds] : [.hours, .minutes]
        return seconds.formatted(.units(allowed: units, width: .abbreviated).locale(locale))
    }
}

// Decides whether a finished ride gets its notification. Remembers what it posted and what was deleted, so a
// ride is never announced twice or after it is gone.
public struct RideNotificationPolicy: Sendable {
    public enum Outcome: Hashable, Sendable {
        case saved
        // A short ride the rider is still being asked about.
        case awaitingDecision
        case discarded
    }

    public enum Decision: Hashable, Sendable {
        case post
        case skip(Reason)
    }

    public enum Reason: Hashable, Sendable {
        case notSaved
        case switchedOff
        case appActive
        case alreadyPosted
        case deleted
    }

    private var posted: Set<UUID> = []
    private var deleted: Set<UUID> = []

    public init() {}

    public mutating func decide(rideID: UUID, outcome: Outcome, isSwitchedOn: Bool, isAppActive: Bool) -> Decision {
        guard outcome == .saved else { return .skip(.notSaved) }
        guard !deleted.contains(rideID) else { return .skip(.deleted) }
        guard !posted.contains(rideID) else { return .skip(.alreadyPosted) }
        guard isSwitchedOn else { return .skip(.switchedOff) }
        guard !isAppActive else { return .skip(.appActive) }
        posted.insert(rideID)
        return .post
    }

    public mutating func rideDeleted(_ rideID: UUID) {
        deleted.insert(rideID)
    }
}
