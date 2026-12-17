import BikeKit
import Foundation
import NavKit
import RideActivity
import WatchLink

// Turns the guidance engine's output and the bike link into Watch cues. It reads the engine; it never changes it.
struct WatchCueGenerator {
    static let approachingDistance = 300.0

    // The same maneuver keeps its key across a reroute, as VoiceGuide's spoken keys do.
    private struct Key: Hashable {
        var coordinate: GeoCoordinate
        var type: ManeuverType

        init(_ maneuver: Maneuver) {
            coordinate = maneuver.coordinate
            type = maneuver.type
        }
    }

    private var approached: Set<Key> = []
    private var turned: Set<Key> = []

    // Once per maneuver, when it is first within 300 m: a short step fires as soon as its maneuver is next.
    // Never within the engine's maneuver-now distance, where the turn cue follows straight away.
    mutating func approaching(_ next: UpcomingManeuver?, status: RouteStatus, nowDistance: Double) -> WatchCue? {
        guard status == .onRoute, let next, next.distance <= Self.approachingDistance else { return nil }
        let key = Key(next.maneuver)
        guard !turned.contains(key), approached.insert(key).inserted, next.distance > nowDistance else { return nil }
        return .approachingTurn(Self.direction(of: next.maneuver))
    }

    mutating func handle(_ event: GuidanceEvent.Kind) -> WatchCue? {
        switch event {
        case .maneuverNow(let maneuver):
            let key = Key(maneuver)
            approached.insert(key)
            // Arrival has its own cue.
            guard maneuver.type != .arrive, turned.insert(key).inserted else { return nil }
            return .turnNow(Self.direction(of: maneuver))
        case .offRoute:
            return .offRoute
        case .arrived:
            return .arrived
        case .approachingManeuver, .passedManeuver, .rerouting, .rerouted, .rerouteFailed:
            return nil
        }
    }

    // The ride recording state does not say whether the phone is still moving, so this fires whenever the link
    // ends while a ride is active and the rider did not end it; the cause travels with the cue.
    func linkChanged(from previous: BikeConnectionState?, to current: BikeConnectionState, isRideActive: Bool, isEndedByOwner: Bool) -> WatchCue? {
        guard previous == .connected, current != .connected, isRideActive, !isEndedByOwner else { return nil }
        return .disconnected
    }

    mutating func reset() {
        approached = []
        turned = []
    }

    static func direction(of maneuver: Maneuver) -> WatchCue.Direction {
        WatchCue.Direction(arrow: RideActivityArrow(maneuver.arrow, isRoundabout: maneuver.isRoundabout))
    }
}
