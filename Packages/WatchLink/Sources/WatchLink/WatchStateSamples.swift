import Foundation
import RideActivity

// Fixed states for the Watch previews and the Developer screen's Watch link tests. No real places.
public enum WatchStateSamples {
    public struct Sample: Identifiable, Hashable, Sendable {
        public var id: String
        public var title: String
        public var state: WatchState
    }

    public static let street = "Ridge Road"

    public static func all(relativeTo now: Date = .now) -> [Sample] {
        let rideStart = now.addingTimeInterval(-24 * 60)
        func navigating(_ arrow: RideActivityArrow, distance: Double, status: WatchState.RouteStatus = .onRoute, bike: WatchState.BikeLink = .connected) -> WatchState {
            WatchState(
                sentAt: now,
                mode: .navigating,
                bike: bike,
                speedKmh: bike == .connected ? 46 : nil,
                gear: bike == .connected ? 4 : nil,
                rpm: bike == .connected ? 6_200 : nil,
                rideStart: rideStart,
                navigation: WatchState.Navigation(
                    arrow: arrow,
                    maneuverID: 3,
                    distanceToManeuver: distance,
                    street: arrow == .arrive ? "Destination" : street,
                    instruction: instruction(arrow, distance: distance),
                    arrival: now.addingTimeInterval(11 * 60),
                    remainingDistance: 8_100,
                    status: status
                )
            )
        }
        return [
            Sample(id: "idle", title: "Idle", state: WatchState(sentAt: now, mode: .idle)),
            Sample(id: "ended", title: "Ride ended", state: WatchState(sentAt: now, mode: .ended, rideStart: rideStart)),
            Sample(id: "ridingUnknownGear", title: "Riding, gear unknown", state: WatchState(sentAt: now, mode: .riding, bike: .connected, speedKmh: 32, gear: nil, rpm: nil, rideStart: rideStart)),
            Sample(id: "riding", title: "Riding, gear and RPM", state: WatchState(sentAt: now, mode: .riding, bike: .connected, speedKmh: 58, gear: 5, rpm: 7_400, rideStart: rideStart)),
            Sample(id: "ridingNeutral", title: "Riding, neutral", state: WatchState(sentAt: now, mode: .riding, bike: .connected, speedKmh: 0, gear: WatchState.neutralGear, rpm: 1_500, rideStart: rideStart)),
            Sample(id: "disconnected", title: "Bike disconnected", state: WatchState(sentAt: now, mode: .riding, bike: .disconnected, rideStart: rideStart)),
            Sample(id: "far", title: "Navigating, far from a turn", state: navigating(.right, distance: 2_400)),
            Sample(id: "approaching", title: "Navigating, approaching", state: navigating(.left, distance: 300)),
            Sample(id: "offRoute", title: "Off route", state: navigating(.left, distance: 300, status: .offRoute)),
            Sample(id: "rerouting", title: "Rerouting", state: navigating(.left, distance: 300, status: .rerouting)),
            Sample(id: "arrived", title: "Arrived", state: navigating(.arrive, distance: 0, status: .arrived)),
            Sample(id: "navigatingDisconnected", title: "Navigating, bike disconnected", state: navigating(.slightRight, distance: 650, bike: .disconnected))
        ]
    }

    // One navigating state per arrow, at the given distance.
    public static func arrow(_ arrow: RideActivityArrow, distance: Double, relativeTo now: Date = .now) -> WatchState {
        WatchState(
            sentAt: now,
            mode: .navigating,
            bike: .connected,
            speedKmh: 40,
            gear: 3,
            rpm: 5_000,
            rideStart: now.addingTimeInterval(-10 * 60),
            navigation: WatchState.Navigation(
                arrow: arrow,
                maneuverID: RideActivityArrow.allCases.firstIndex(of: arrow) ?? 0,
                distanceToManeuver: distance,
                street: arrow == .arrive ? "Destination" : street,
                instruction: instruction(arrow, distance: distance),
                arrival: now.addingTimeInterval(9 * 60),
                remainingDistance: max(distance, 0) + 3_000,
                status: arrow == .arrive && distance == 0 ? .arrived : .onRoute
            )
        )
    }

    static func instruction(_ arrow: RideActivityArrow, distance: Double) -> String {
        let action = switch arrow {
        case .straight: "continue straight"
        case .slightRight: "bear right"
        case .right: "turn right"
        case .sharpRight: "turn sharp right"
        case .slightLeft: "bear left"
        case .left: "turn left"
        case .sharpLeft: "turn sharp left"
        case .uTurn: "make a U-turn"
        case .arrive: "arrive at your destination"
        case .roundabout: "enter the roundabout"
        }
        let onto = arrow == .arrive ? "" : " onto \(street)"
        return "In \(Int(distance)) metres, \(action)\(onto)"
    }
}
