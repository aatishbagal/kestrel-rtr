import Foundation

public struct RideActivitySample: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var attributes: RideActivityAttributes
    public var state: RideActivityState
}

// Fixed states for previews and the Developer screen's test activity.
public enum RideActivitySamples {
    public static let longStreet = "Senapati Bapat Road Service Lane towards Symbiosis International University"
    static let rideLength: TimeInterval = 32 * 60 + 59

    public static func all(relativeTo now: Date = .now) -> [RideActivitySample] {
        let start = now.addingTimeInterval(-rideLength)
        let sortie = RideActivityAttributes(rideStartDate: start, rideKind: .sortie)
        let auto = RideActivityAttributes(rideStartDate: start, rideKind: .auto)
        return [
            RideActivitySample(id: "ridingConnected", title: "Riding, connected", attributes: sortie, state: riding(start: start)),
            RideActivitySample(id: "ridingDisconnected", title: "Riding, disconnected", attributes: auto, state: riding(start: start, connected: false)),
            RideActivitySample(id: "navigatingFar", title: "Navigating, far from the turn", attributes: sortie, state: navigating(start: start, now: now, arrow: .right, distance: 1_430, street: "Baner Road")),
            RideActivitySample(id: "navigatingNear", title: "Navigating, approaching a turn", attributes: sortie, state: navigating(start: start, now: now, arrow: .slightLeft, distance: 75, street: "University Road")),
            RideActivitySample(id: "navigatingLongStreet", title: "Navigating, long street name", attributes: sortie, state: navigating(start: start, now: now, arrow: .roundabout, distance: 320, street: longStreet)),
            RideActivitySample(id: "offRoute", title: "Off route", attributes: sortie, state: navigating(start: start, now: now, arrow: .left, distance: 540, street: "Baner Road", status: .offRoute)),
            RideActivitySample(id: "rerouting", title: "Rerouting", attributes: sortie, state: navigating(start: start, now: now, arrow: .left, distance: 540, street: "Baner Road", status: .rerouting)),
            RideActivitySample(id: "arrived", title: "Arrived", attributes: sortie, state: navigating(start: start, now: now, arrow: .arrive, distance: 0, street: "Pashan Lake", status: .arrived)),
            RideActivitySample(id: "confirmEndRide", title: "End ride confirmation", attributes: sortie, state: with(riding(start: start), pendingEnd: .ride)),
            RideActivitySample(id: "confirmShortRide", title: "Short ride confirmation", attributes: sortie, state: with(riding(start: now.addingTimeInterval(-90), distance: 40), pendingEnd: .shortRide)),
            RideActivitySample(id: "confirmEndNavigation", title: "End navigation confirmation", attributes: sortie, state: with(navigating(start: start, now: now, arrow: .right, distance: 1_430, street: "Baner Road"), pendingEnd: .navigation)),
            RideActivitySample(id: "ended", title: "Ended", attributes: sortie, state: ended(start: start))
        ]
    }

    public static func riding(start: Date, connected: Bool = true, distance: Double = 10_340) -> RideActivityState {
        RideActivityState(
            connection: connected ? "Connected" : "Disconnected",
            isConnected: connected,
            distance: distance,
            topSpeed: connected ? 96 : nil,
            timerStart: start,
            bikeName: "Test Bike"
        )
    }

    public static func navigating(
        start: Date,
        now: Date,
        arrow: RideActivityArrow,
        distance: Double,
        street: String?,
        status: RideActivityState.Navigation.Status = .onRoute
    ) -> RideActivityState {
        var state = riding(start: start)
        state.mode = .navigating
        state.navigation = RideActivityState.Navigation(
            arrow: arrow,
            maneuverIndex: 3,
            distanceToManeuver: distance,
            street: street,
            arrival: now.addingTimeInterval(status == .arrived ? 0 : 14 * 60),
            remainingDistance: status == .arrived ? 0 : 8_200,
            status: status
        )
        return state
    }

    public static func ended(start: Date) -> RideActivityState {
        var state = riding(start: start)
        state.summary = RideActivityState.Summary(distance: "10.3 km", duration: "32m 59s", rideID: nil)
        return state
    }

    static func with(_ state: RideActivityState, pendingEnd: RideActivityState.PendingEnd) -> RideActivityState {
        var state = state
        state.pendingEnd = pendingEnd
        return state
    }
}
