import Foundation
import Observation
import RideActivity

// Drives a separate test activity from the Developer screen, so layouts can be checked without riding.
@MainActor
@Observable
final class LiveActivityTester {
    private(set) var activityID: String?
    private(set) var message: String?

    @ObservationIgnored private let host: any ActivityHosting
    @ObservationIgnored private let clock: () -> Date

    init(host: any ActivityHosting, clock: @escaping () -> Date = { .now }) {
        self.host = host
        self.clock = clock
    }

    func start(_ sample: RideActivitySample) {
        endNow()
        guard host.areActivitiesEnabled else {
            message = LiveActivityController.disabledReason
            return
        }
        do {
            activityID = try host.start(sample.attributes, state: sample.state)
            message = nil
        } catch {
            message = switch error {
            case .disabled: LiveActivityController.disabledReason
            case .appInBackground: "Open Kestrel to start a Live Activity."
            case .failed(let reason): "The Live Activity could not start: \(reason)"
            }
        }
    }

    // The ride kind and start time are fixed when the activity starts; only the state changes here.
    func update(_ sample: RideActivitySample) {
        guard let activityID else { return }
        host.update(activityID, state: sample.state)
    }

    func endWithSummary(_ sample: RideActivitySample) {
        guard let activityID else { return }
        var state = sample.state
        state.pendingEnd = nil
        state.navigation = nil
        state.mode = .riding
        state.summary = state.summary ?? RideActivityState.Summary(
            distance: RideActivityFormatting.rideDistance(state.distance),
            duration: Duration.seconds(clock().timeIntervalSince(state.timerStart)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow)),
            rideID: nil
        )
        host.end(activityID, state: state, dismissal: .after(clock().addingTimeInterval(LiveActivityController.summaryVisibleDuration)))
        self.activityID = nil
    }

    func endNow() {
        guard let activityID else { return }
        host.end(activityID, state: nil, dismissal: .immediate)
        self.activityID = nil
    }
}
