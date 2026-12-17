import Foundation

// When the dashboard's controls show. A tap reveals them and they hide after the timeout without touches,
// or with a tap outside them. They stay while a finger is down or the end-ride panel waits for an answer.
nonisolated struct DashboardControls: Equatable {
    private(set) var isVisible = false
    private(set) var isConfirmingEnd = false
    private(set) var hidesAt: Date?
    private var isTouching = false

    mutating func dashboardTapped(at now: Date) {
        if isVisible {
            hide()
        } else {
            isVisible = true
            scheduleHiding(from: now)
        }
    }

    mutating func touchBegan() {
        guard isVisible else { return }
        isTouching = true
        hidesAt = nil
    }

    mutating func touchEnded(at now: Date) {
        guard isTouching else { return }
        isTouching = false
        scheduleHiding(from: now)
    }

    mutating func confirmEnd() {
        isVisible = true
        isConfirmingEnd = true
        hidesAt = nil
    }

    mutating func keepRiding() {
        hide()
    }

    mutating func advance(to now: Date) {
        guard let hidesAt, now >= hidesAt else { return }
        hide()
    }

    private mutating func scheduleHiding(from now: Date) {
        hidesAt = isConfirmingEnd ? nil : now.addingTimeInterval(LandscapeTokens.dashboardControlsTimeout)
    }

    private mutating func hide() {
        self = DashboardControls()
    }
}
