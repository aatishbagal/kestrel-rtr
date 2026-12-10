import Foundation
import WatchKit
import WatchLink

// Plays cue patterns one after another; a cue that has gone stale while waiting is skipped. Nothing loops.
@MainActor
final class WatchHaptics {
    private var queue: [WatchCueMessage] = []
    private var player: Task<Void, Never>?

    func play(_ message: WatchCueMessage) {
        queue.append(message)
        guard player == nil else { return }
        player = Task { [weak self] in
            await self?.drain()
        }
    }

    private func drain() async {
        while !queue.isEmpty {
            let message = queue.removeFirst()
            guard !message.isStale(at: .now) else { continue }
            let pattern = message.cue.hapticPattern
            for (index, tone) in pattern.tones.enumerated() {
                if index > 0 {
                    try? await Task.sleep(for: .seconds(WatchHapticPattern.pulseGap))
                }
                WKInterfaceDevice.current().play(Self.type(for: tone))
            }
            try? await Task.sleep(for: .seconds(WatchHapticPattern.pulseGap))
        }
        player = nil
    }

    static func type(for tone: WatchHapticTone) -> WKHapticType {
        switch tone {
        case .navigationLeftTurn: .navigationLeftTurn
        case .navigationRightTurn: .navigationRightTurn
        case .navigationGenericManeuver: .navigationGenericManeuver
        case .failure: .failure
        case .retry: .retry
        case .success: .success
        }
    }
}
