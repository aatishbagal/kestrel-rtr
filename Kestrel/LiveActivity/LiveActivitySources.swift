import BikeKit
import Foundation
import NavKit
import RideActivity

// Feeds the controller from the ride recording service and the navigation session.
extension LiveActivityController {
    static let refreshInterval = Duration.seconds(1)

    func connect(ride: RideRecordingService, navigation: NavigationSession) {
        endRide = { [weak ride] saving in
            ride?.endRide(saving: saving)
        }
        endNavigation = { [weak navigation] in
            navigation?.end()
        }
        isRideShort = { [weak ride] in
            ride?.isActiveRideShort ?? false
        }
        ride.onRideEvent = { [weak self, weak ride, weak navigation] event in
            guard let self, let ride else { return }
            switch event {
            case .started(let active):
                rideStarted(Self.attributes(of: active), snapshot: Self.snapshot(of: active, status: ride.status))
                if let navigation {
                    refreshNavigation(navigation)
                }
            case .ended(let finished, let outcome):
                rideEnded(summary: Self.summary(for: finished, outcome: outcome))
            }
        }
        reconcile(with: ride.activeRide.map(Self.attributes(of:)))
    }

    func run(ride: RideRecordingService, navigation: NavigationSession) async {
        var engineID: ObjectIdentifier?
        var events: Task<Void, Never>?
        while !Task.isCancelled {
            if let active = ride.activeRide {
                rideUpdated(Self.snapshot(of: active, status: ride.status))
            }
            refreshNavigation(navigation)
            let engine = navigation.isActive ? navigation.guidance : nil
            let id = engine.map(ObjectIdentifier.init)
            if id != engineID {
                engineID = id
                events?.cancel()
                events = engine.map { engine in
                    let stream = engine.events()
                    return Task { [weak self] in
                        for await _ in stream {
                            self?.guidanceEventOccurred()
                        }
                    }
                }
            }
            tick()
            try? await Task.sleep(for: Self.refreshInterval)
        }
        events?.cancel()
    }

    private func refreshNavigation(_ navigation: NavigationSession) {
        guard let current, !current.isEnded else { return }
        if navigation.isActive, let guidance = navigation.guidance {
            navigationUpdated(Self.navigation(from: guidance.state, destinationName: navigation.destination?.name))
        } else if current.navigation != nil {
            navigationUpdated(nil)
        }
    }

    static func attributes(of ride: RideRecordingService.ActiveRide) -> RideActivityAttributes {
        RideActivityAttributes(rideStartDate: ride.startedAt, rideKind: ride.kind == .sortie ? .sortie : .auto)
    }

    static func snapshot(of ride: RideRecordingService.ActiveRide, status: BikeStatus) -> RideSnapshot {
        RideSnapshot(isConnected: status.connection == .connected, distance: ride.distanceMetres, topSpeed: ride.topSpeed)
    }
}
