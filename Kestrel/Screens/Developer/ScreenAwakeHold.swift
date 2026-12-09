import BikeKit
import SwiftUI

// Keeps the screen from idling while a real-bike session is connected on the Developer screen in the
// foreground, and puts the idle timer back as it found it once any of that stops.
@MainActor
final class ScreenAwakeHold {
    private let readIdleTimerDisabled: () -> Bool
    private let writeIdleTimerDisabled: (Bool) -> Void
    private var previous: Bool?

    init(
        readIdleTimerDisabled: @escaping () -> Bool = { UIApplication.shared.isIdleTimerDisabled },
        writeIdleTimerDisabled: @escaping (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }
    ) {
        self.readIdleTimerDisabled = readIdleTimerDisabled
        self.writeIdleTimerDisabled = writeIdleTimerDisabled
    }

    var isHolding: Bool {
        previous != nil
    }

    func update(holding: Bool) {
        if holding, previous == nil {
            previous = readIdleTimerDisabled()
            writeIdleTimerDisabled(true)
        } else if !holding, let previous {
            writeIdleTimerDisabled(previous)
            self.previous = nil
        }
    }

    static func shouldHold(isOnScreen: Bool, scenePhase: ScenePhase, source: BikeSource, phase: BLEBikeService.Phase) -> Bool {
        isOnScreen && scenePhase == .active && source == .real && phase == .connected
    }
}
