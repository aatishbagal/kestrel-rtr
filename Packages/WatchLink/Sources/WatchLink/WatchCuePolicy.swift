import Foundation

extension WatchState {
    // A state that arrives after a newer one (a late live message, or the stored context) is ignored.
    public func isNewer(than other: WatchState) -> Bool {
        sentAt > other.sentAt || (sentAt == other.sentAt && sequence > other.sequence)
    }
}

public enum WatchCuePolicy {
    // Ride cues play only during a ride with the workout running and cues on; test cues play whenever they are fresh.
    public static func shouldPlay(_ message: WatchCueMessage, state: WatchState, isWorkoutRunning: Bool, at now: Date) -> Bool {
        guard !message.isStale(at: now) else { return false }
        if message.isTest { return true }
        return state.mode.isRideActive && state.cuesEnabled && isWorkoutRunning
    }
}
