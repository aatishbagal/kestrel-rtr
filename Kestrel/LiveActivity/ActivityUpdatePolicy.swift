import Foundation
import RideActivity

// iOS limits how often a Live Activity refreshes, so the app only pushes at these thresholds.
enum ActivityUpdatePolicy {
    enum Trigger: Int, Comparable {
        case none
        case ridingStats
        case distance
        case significant
        case immediate

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    static let ridingStatsInterval: TimeInterval = 30
    static let minimumInterval: TimeInterval = 5
    static let farStep = 100.0
    static let nearStep = 25.0
    static let nearDistance = 200.0

    static func trigger(from old: RideActivityState?, to new: RideActivityState) -> Trigger {
        guard let old else { return .immediate }
        guard old != new else { return .none }
        if old.pendingEnd != new.pendingEnd || old.isEnded != new.isEnded {
            return .immediate
        }
        if old.mode != new.mode || old.isConnected != new.isConnected || old.connection != new.connection || old.bikeName != new.bikeName {
            return .significant
        }
        if let next = new.navigation {
            guard let previous = old.navigation else { return .significant }
            if previous.maneuverIndex != next.maneuverIndex || previous.arrow != next.arrow
                || previous.street != next.street || previous.status != next.status {
                return .significant
            }
            if distanceMark(previous.distanceToManeuver) != distanceMark(next.distanceToManeuver) {
                return .distance
            }
        } else if old.navigation != nil {
            return .significant
        }
        if old.distance != new.distance || old.topSpeed != new.topSpeed {
            return .ridingStats
        }
        // Arrival time and remaining distance alone wait for the next push.
        return .none
    }

    // Which 100 m (far) or 25 m (inside 200 m) band the distance is in; a push happens on crossing into a new band.
    static func distanceMark(_ distanceToManeuver: Double) -> Int {
        let distance = max(distanceToManeuver, 0)
        if distance > nearDistance {
            return Int((distance / farStep).rounded(.up))
        }
        return -1 - Int((distance / nearStep).rounded(.up))
    }

    static func earliestPush(for trigger: Trigger, lastPush: Date?) -> Date? {
        switch trigger {
        case .none:
            nil
        case .immediate:
            .distantPast
        case .ridingStats:
            lastPush.map { $0.addingTimeInterval(ridingStatsInterval) } ?? .distantPast
        case .distance, .significant:
            lastPush.map { $0.addingTimeInterval(minimumInterval) } ?? .distantPast
        }
    }
}
