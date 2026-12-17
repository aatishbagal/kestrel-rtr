import Foundation
import Observation
import WatchLink

@MainActor
@Observable
final class WatchModel {
    private(set) var state = WatchState.idle

    @ObservationIgnored let workout: WorkoutSession
    @ObservationIgnored private let link: PhoneLink?
    @ObservationIgnored private let haptics: WatchHaptics?

    init(link: PhoneLink? = PhoneLink(), haptics: WatchHaptics? = WatchHaptics(), workout: WorkoutSession = WorkoutSession(), state: WatchState = .idle) {
        self.link = link
        self.haptics = haptics
        self.workout = workout
        self.state = state
        link?.onMessage = { [weak self] message in
            self?.received(message)
        }
    }

    func start() {
        link?.activate()
    }

    // Plain text under the pages when cues cannot play.
    var cueNote: String? {
        guard state.mode.isRideActive, state.cuesEnabled else { return nil }
        return switch workout.phase {
        case .denied, .unavailable, .failed: WatchPresentation.cuesNeedWorkout
        case .idle, .requesting, .running: nil
        }
    }

    func repeatInstruction() {
        link?.send(.command(WatchCommandMessage(command: .repeatInstruction)))
    }

    private func received(_ message: WatchMessage) {
        switch message {
        case .state(let next):
            guard next.isNewer(than: state) else { return }
            state = next
            syncWorkout()
        case .cue(let cue):
            guard WatchCuePolicy.shouldPlay(cue, state: state, isWorkoutRunning: workout.isRunning, at: .now) else { return }
            haptics?.play(cue)
        case .command:
            break
        }
    }

    private func syncWorkout() {
        if state.mode.isRideActive {
            Task { await workout.start() }
        } else {
            workout.end()
        }
    }
}
