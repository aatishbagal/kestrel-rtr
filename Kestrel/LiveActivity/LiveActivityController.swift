import Foundation
import NavKit
import Observation
import RideActivity

// One Live Activity per ride. It starts with the ride, switches to navigating while a
// navigation session is active, and ends with a short summary when the ride ends.
@MainActor
@Observable
final class LiveActivityController: RideActivityActionHandling {
    struct RideSnapshot: Equatable {
        var isConnected: Bool
        var distance: Double
        var topSpeed: Double?
    }

    static let summaryVisibleDuration: TimeInterval = 4 * 60
    static let confirmationTimeout: TimeInterval = 15
    static let disabledReason = "Live Activities are turned off for Kestrel. Turn them on in Settings, Kestrel."
    static let backgroundReason = "This ride started while Kestrel was in the background. Its Live Activity appears when you next open Kestrel."

    private(set) var activityID: String?
    private(set) var problem: String?

    @ObservationIgnored var endRide: (_ saving: Bool) -> Void = { _ in }
    @ObservationIgnored var endNavigation: () -> Void = {}
    @ObservationIgnored var isRideShort: () -> Bool = { false }
    @ObservationIgnored var bikeName: () -> String? = { nil }

    @ObservationIgnored let host: any ActivityHosting
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var attributes: RideActivityAttributes?
    @ObservationIgnored private(set) var current: RideActivityState?
    @ObservationIgnored private var pushed: RideActivityState?
    @ObservationIgnored private var lastPush: Date?
    @ObservationIgnored private var dueDate: Date?
    @ObservationIgnored private var hasGuidanceEvent = false
    @ObservationIgnored private var pendingEndExpiry: Date?
    @ObservationIgnored private var isWaitingForForeground = false

    init(host: any ActivityHosting, clock: @escaping () -> Date = { .now }) {
        self.host = host
        self.clock = clock
    }

    var areActivitiesEnabled: Bool {
        host.areActivitiesEnabled
    }

    // At launch: keeps the activity of a ride that is still recording and ends any left over from an earlier run.
    func reconcile(with ride: RideActivityAttributes?) {
        for activity in host.activities() {
            if activityID == nil, let ride, activity.attributes == ride {
                adopt(activity)
            } else if activity.id != activityID {
                host.end(activity.id, state: nil, dismissal: .immediate)
            }
        }
    }

    func rideStarted(_ ride: RideActivityAttributes, snapshot: RideSnapshot, at now: Date? = nil) {
        let now = now ?? clock()
        if activityID != nil, attributes == ride { return }
        if let activityID {
            host.end(activityID, state: nil, dismissal: .immediate)
        }
        reset()
        attributes = ride
        current = RideActivityState(
            connection: Self.connectionText(snapshot.isConnected),
            isConnected: snapshot.isConnected,
            distance: snapshot.distance,
            topSpeed: snapshot.topSpeed,
            timerStart: ride.rideStartDate,
            bikeName: bikeName()
        )
        if let existing = host.activities().first(where: { $0.attributes == ride }) {
            adopt(existing)
            evaluate(at: now)
        } else {
            start(at: now)
        }
    }

    func appBecameActive(at now: Date? = nil) {
        guard isWaitingForForeground, activityID == nil, current?.isEnded == false else { return }
        start(at: now ?? clock())
    }

    func rideUpdated(_ snapshot: RideSnapshot, at now: Date? = nil) {
        guard var state = current, !state.isEnded else { return }
        state.connection = Self.connectionText(snapshot.isConnected)
        state.isConnected = snapshot.isConnected
        state.distance = snapshot.distance
        state.topSpeed = snapshot.topSpeed
        current = state
        evaluate(at: now ?? clock())
    }

    func bikeRenamed(_ name: String, at now: Date? = nil) {
        guard var state = current, !state.isEnded else { return }
        state.bikeName = name
        current = state
        evaluate(at: now ?? clock())
    }

    func navigationUpdated(_ navigation: RideActivityState.Navigation?, at now: Date? = nil) {
        guard var state = current, !state.isEnded else { return }
        state.navigation = navigation
        state.mode = navigation == nil ? .riding : .navigating
        if navigation == nil, state.pendingEnd == .navigation {
            state.pendingEnd = nil
            pendingEndExpiry = nil
        }
        current = state
        evaluate(at: now ?? clock())
    }

    func guidanceEventOccurred(at now: Date? = nil) {
        hasGuidanceEvent = true
        evaluate(at: now ?? clock())
    }

    // A nil summary (a discarded ride) removes the activity straight away.
    func rideEnded(summary: RideActivityState.Summary?, at now: Date? = nil) {
        defer { reset() }
        guard let activityID else { return }
        guard let summary, var state = current else {
            host.end(activityID, state: nil, dismissal: .immediate)
            return
        }
        state.mode = .riding
        state.navigation = nil
        state.pendingEnd = nil
        state.summary = summary
        host.end(activityID, state: state, dismissal: .after((now ?? clock()).addingTimeInterval(Self.summaryVisibleDuration)))
    }

    func tick(at now: Date? = nil) {
        let now = now ?? clock()
        if let pendingEndExpiry, now >= pendingEndExpiry {
            setPendingEnd(nil, at: now)
        }
        if let dueDate, now >= dueDate {
            self.dueDate = nil
            if current != pushed {
                push(at: now)
            }
        }
    }

    func handle(_ action: RideActivityAction) {
        let now = clock()
        guard let state = current, !state.isEnded else { return }
        switch action {
        case .requestEndRide:
            setPendingEnd(isRideShort() ? .shortRide : .ride, at: now)
        case .endRide:
            endRide(true)
        case .discardRide:
            // Matches the in-app panel: only a ride under 100 m offers Discard.
            guard isRideShort() else { return }
            endRide(false)
        case .requestEndNavigation:
            guard state.isNavigating else { return }
            setPendingEnd(.navigation, at: now)
        case .endNavigation:
            guard state.isNavigating else { return }
            endNavigation()
            navigationUpdated(nil, at: now)
        case .cancelEnd:
            setPendingEnd(nil, at: now)
        }
    }

    private func start(at now: Date) {
        guard let attributes, let current else { return }
        guard host.areActivitiesEnabled else {
            problem = Self.disabledReason
            return
        }
        do {
            activityID = try host.start(attributes, state: current)
            pushed = current
            lastPush = now
            problem = nil
            isWaitingForForeground = false
        } catch {
            switch error {
            case .disabled:
                problem = Self.disabledReason
            case .appInBackground:
                isWaitingForForeground = true
                problem = Self.backgroundReason
            case .failed(let message):
                problem = "The Live Activity could not start: \(message)"
            }
        }
    }

    private func adopt(_ activity: HostedActivity) {
        activityID = activity.id
        attributes = activity.attributes
        if current == nil {
            current = activity.state
        }
        pushed = activity.state
        lastPush = nil
        problem = nil
    }

    private func setPendingEnd(_ pendingEnd: RideActivityState.PendingEnd?, at now: Date) {
        guard var state = current, state.pendingEnd != pendingEnd else { return }
        state.pendingEnd = pendingEnd
        current = state
        pendingEndExpiry = pendingEnd == nil ? nil : now.addingTimeInterval(Self.confirmationTimeout)
        evaluate(at: now)
    }

    private func evaluate(at now: Date) {
        guard activityID != nil, let current else { return }
        var trigger = ActivityUpdatePolicy.trigger(from: pushed, to: current)
        if hasGuidanceEvent, current != pushed {
            trigger = max(trigger, .significant)
        }
        guard let earliest = ActivityUpdatePolicy.earliestPush(for: trigger, lastPush: lastPush) else { return }
        if earliest <= now {
            push(at: now)
        } else {
            dueDate = min(dueDate ?? earliest, earliest)
        }
    }

    private func push(at now: Date) {
        guard let activityID, let current else { return }
        host.update(activityID, state: current)
        pushed = current
        lastPush = now
        dueDate = nil
        hasGuidanceEvent = false
    }

    private func reset() {
        activityID = nil
        attributes = nil
        current = nil
        pushed = nil
        lastPush = nil
        dueDate = nil
        hasGuidanceEvent = false
        pendingEndExpiry = nil
        isWaitingForForeground = false
    }

    static func connectionText(_ isConnected: Bool) -> String {
        isConnected ? "Connected" : "Disconnected"
    }
}

extension LiveActivityController {
    static func navigation(from state: GuidanceState, destinationName: String?) -> RideActivityState.Navigation {
        let next = state.status == .arrived ? nil : state.nextManeuver
        let arrow = next.map { RideActivityArrow($0.maneuver.arrow, isRoundabout: $0.maneuver.isRoundabout) }
            ?? (state.status == .arrived ? .arrive : .straight)
        return RideActivityState.Navigation(
            arrow: arrow,
            maneuverIndex: next?.maneuver.stepIndex ?? -1,
            distanceToManeuver: next?.distance ?? 0,
            street: next.map { GuidancePhrasing.title(for: $0.maneuver) } ?? destinationName,
            arrival: state.estimatedArrival,
            remainingDistance: state.remainingDistance,
            status: RideActivityState.Navigation.Status(state.status)
        )
    }

    static func summary(for ride: Ride, outcome: RideRecordingService.RideEvent.Outcome) -> RideActivityState.Summary? {
        switch outcome {
        case .discarded:
            nil
        case .saved:
            RideActivityState.Summary(distance: ride.summaryDistance, duration: ride.summaryDuration, rideID: ride.id)
        case .awaitingDecision:
            RideActivityState.Summary(distance: ride.summaryDistance, duration: ride.summaryDuration, rideID: nil)
        }
    }
}

extension RideActivityState.Navigation.Status {
    init(_ status: RouteStatus) {
        self = switch status {
        case .onRoute: .onRoute
        case .offRoute: .offRoute
        case .rerouting: .rerouting
        case .rerouteFailed: .rerouteFailed
        case .arrived: .arrived
        }
    }
}
