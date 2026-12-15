import BikeKit
import SwiftUI

protocol IdleTimerControlling: AnyObject {
    var isIdleTimerDisabled: Bool { get set }
}

extension UIApplication: IdleTimerControlling {}

// Keeps the screen from idling while its owner needs it (a connected real bike on the Developer screen, or
// the landscape ride dashboard), and puts the idle timer back as it found it once that stops.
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

    convenience init(idleTimer: any IdleTimerControlling) {
        self.init(
            readIdleTimerDisabled: { idleTimer.isIdleTimerDisabled },
            writeIdleTimerDisabled: { idleTimer.isIdleTimerDisabled = $0 }
        )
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

    // Another owner, such as navigation, put the timer back while this one still needs the screen on.
    func reclaim() {
        guard isHolding else { return }
        previous = readIdleTimerDisabled()
        writeIdleTimerDisabled(true)
    }

    static func shouldHold(isOnScreen: Bool, scenePhase: ScenePhase, source: BikeSource, phase: BLEBikeService.Phase) -> Bool {
        isOnScreen && scenePhase == .active && source == .real && phase == .connected
    }
}
