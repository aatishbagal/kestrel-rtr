import Foundation
import HealthKit
import Observation

// Keeps the app running with the wrist down during a ride. No builder collects samples, so ending the
// session saves nothing to Health.
@MainActor
@Observable
final class WorkoutSession: NSObject {
    enum Phase: Equatable {
        case idle
        case requesting
        case running
        case denied
        case unavailable
        case failed(String)
    }

    private(set) var phase = Phase.idle

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var wantsRunning = false

    var isRunning: Bool {
        phase == .running
    }

    func start() async {
        wantsRunning = true
        guard session == nil, phase != .requesting else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            phase = .unavailable
            return
        }
        let workoutType = HKObjectType.workoutType()
        if store.authorizationStatus(for: workoutType) == .notDetermined {
            phase = .requesting
            try? await store.requestAuthorization(toShare: [workoutType], read: [])
        }
        guard store.authorizationStatus(for: workoutType) == .sharingAuthorized else {
            phase = .denied
            return
        }
        guard wantsRunning, session == nil else {
            phase = session == nil ? .idle : phase
            return
        }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .other
        configuration.locationType = .outdoor
        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            session.delegate = self
            session.startActivity(with: .now)
            self.session = session
            phase = .running
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func end() {
        wantsRunning = false
        session?.end()
        session = nil
        if phase == .running || phase == .requesting {
            phase = .idle
        }
    }

    private func sessionEnded(_ ended: HKWorkoutSession, error: String?) {
        guard session === ended else { return }
        session = nil
        phase = error.map(Phase.failed) ?? .idle
    }
}

extension WorkoutSession: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        Task { @MainActor in self.sessionEnded(workoutSession, error: nil) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let reason = error.localizedDescription
        Task { @MainActor in self.sessionEnded(workoutSession, error: reason) }
    }
}
