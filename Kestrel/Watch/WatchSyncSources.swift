import BikeKit
import Foundation
import NavKit
import RideActivity
import WatchLink

// Feeds the Watch from the bike source, the ride recording service and the navigation session.
extension WatchSyncService {
    static let refreshInterval = Duration.milliseconds(250)

    func run(ride: RideRecordingService, navigation: NavigationSession, bike: KestrelBikeService) async {
        repeatInstruction = { [weak self, weak navigation] in
            guard let navigation, navigation.isActive else { return }
            self?.voiceGuide?.repeatInstruction(for: navigation.guidance?.state)
        }
        start()
        var source = bike.source
        var engineID: ObjectIdentifier?
        var events: Task<Void, Never>?
        while !Task.isCancelled {
            let sourceChanged = bike.source != source
            source = bike.source
            let guidance = navigation.isActive ? navigation.guidance : nil
            update(
                Self.inputs(ride: ride, navigation: navigation, bike: bike.status),
                guidance: guidance?.state,
                nowDistance: guidance?.configuration.maneuverNowDistance ?? GuidanceConfiguration.standard.maneuverNowDistance,
                disconnectCause: { Self.disconnectCause(of: bike, sourceChanged: sourceChanged) }
            )
            flush(at: .now)
            let id = guidance.map(ObjectIdentifier.init)
            if id != engineID {
                engineID = id
                events?.cancel()
                events = guidance.map { engine in
                    let stream = engine.events()
                    return Task { [weak self] in
                        for await event in stream {
                            self?.handle(event.kind)
                        }
                    }
                }
            }
            try? await Task.sleep(for: Self.refreshInterval)
        }
        events?.cancel()
    }

    static func inputs(ride: RideRecordingService, navigation: NavigationSession, bike: BikeStatus) -> Inputs {
        let guidance = navigation.isActive ? navigation.guidance : nil
        return Inputs(
            rideStart: ride.activeRide?.startedAt,
            navigationStart: navigation.isActive ? navigation.startedAt : nil,
            bike: bike,
            navigation: guidance.map { Self.navigation(from: $0.state, destinationName: navigation.destination?.name) }
        )
    }

    // The Live Activity's arrow, step, street and status, plus the sentence VoiceGuide would speak.
    static func navigation(from state: GuidanceState, destinationName: String?) -> WatchState.Navigation {
        let shared = LiveActivityController.navigation(from: state, destinationName: destinationName)
        let instruction = state.status == .arrived ? nil : state.nextManeuver.map {
            GuidancePhrasing.approaching($0.maneuver, distance: $0.distance)
        }
        return WatchState.Navigation(
            arrow: shared.arrow,
            maneuverID: shared.maneuverIndex,
            distanceToManeuver: shared.distanceToManeuver,
            street: shared.street,
            instruction: instruction,
            arrival: shared.arrival,
            remainingDistance: shared.remainingDistance,
            status: WatchState.RouteStatus(rawValue: shared.status.rawValue) ?? .fallback
        )
    }

    static func disconnectCause(of bike: KestrelBikeService, sourceChanged: Bool) -> (text: String?, isEndedByOwner: Bool) {
        if sourceChanged {
            return ("Source switched", true)
        }
        switch bike.source {
        case .mock:
            return ("Demo data", false)
        case .real:
            let cause = bike.real.lastDisconnectCause
            return (cause?.note, cause?.endedByOwner ?? false)
        }
    }
}
