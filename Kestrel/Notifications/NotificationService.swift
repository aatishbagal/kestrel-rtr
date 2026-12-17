import Foundation
import Observation
import RideActivity

// Posts Kestrel's local notifications and hands a tapped one's destination to RootTabView.
@Observable
final class NotificationService {
    // Nil until iOS has been asked for the first time.
    private(set) var authorization: NotificationAuthorization? {
        didSet {
            if authorization != oldValue {
                onAuthorizationChanged?()
            }
        }
    }
    // Where a tapped notification leads. RootTabView opens it and clears it.
    var openedRoute: AppRoute?

    @ObservationIgnored var onAuthorizationChanged: (() -> Void)?
    @ObservationIgnored private let host: any NotificationHosting
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isAppActive: () -> Bool
    @ObservationIgnored private var ridePolicy = RideNotificationPolicy()

    init(host: any NotificationHosting, defaults: UserDefaults = .standard, isAppActive: @escaping () -> Bool) {
        self.host = host
        self.defaults = defaults
        self.isAppActive = isAppActive
        host.onOpen = { [weak self] route in
            self?.openedRoute = route
        }
    }

    func connect(ride: RideRecordingService, deletion: RideDeletion) {
        ride.onRideOutcome = { [weak self] ride, outcome in
            self?.rideFinished(ride, outcome: outcome)
        }
        deletion.onRideDeleted = { [weak self] id in
            self?.rideDeleted(id)
        }
    }

    func refreshAuthorization() async {
        authorization = await host.authorization()
    }

    func requestAuthorization() async {
        authorization = await host.requestAuthorization()
    }

    func post(_ notification: LocalNotification) {
        host.post(notification)
    }

    func remove(identifiers: [String]) {
        host.remove(identifiers: identifiers)
    }

    func replaceScheduled(identifierPrefixes: [String], with notifications: [ScheduledNotification]) async {
        await host.replaceScheduled(identifierPrefixes: identifierPrefixes, with: notifications)
    }

    private var announcesRides: Bool {
        defaults.object(forKey: SettingsKeys.notifiesRideRecorded) as? Bool ?? true
    }

    func rideFinished(_ ride: Ride, outcome: RideRecordingService.RideEvent.Outcome) {
        let decision = ridePolicy.decide(
            rideID: ride.id,
            outcome: RideNotificationPolicy.Outcome(outcome),
            isSwitchedOn: announcesRides,
            isAppActive: isAppActive()
        )
        guard decision == .post else { return }
        let text = RideNotification(rideID: ride.id, name: ride.name, distance: ride.distance, duration: ride.duration)
        host.post(LocalNotification(
            identifier: text.identifier,
            title: text.title,
            body: text.body,
            threadIdentifier: RideNotification.threadIdentifier,
            route: .ride(ride.id)
        ))
    }

    func rideDeleted(_ id: UUID) {
        ridePolicy.rideDeleted(id)
        host.remove(identifiers: [RideNotification.identifier(for: id)])
    }
}

extension RideNotificationPolicy.Outcome {
    init(_ outcome: RideRecordingService.RideEvent.Outcome) {
        self = switch outcome {
        case .saved: .saved
        case .awaitingDecision: .awaitingDecision
        case .discarded: .discarded
        }
    }
}
