import Foundation
import SwiftUI

// How hard the dashboard works. Low Power Mode turns the value animations off; a hot phone also holds the
// glow still and slows the live values down.
nonisolated struct DashboardPace: Equatable {
    static let slowedRefreshInterval: TimeInterval = 0.5

    let isSlowed: Bool
    let animatesValues: Bool

    init(thermalState: ProcessInfo.ThermalState, isLowPowerModeEnabled: Bool) {
        isSlowed = switch thermalState {
        case .serious, .critical: true
        case .nominal, .fair: false
        @unknown default: false
        }
        animatesValues = !isSlowed && !isLowPowerModeEnabled
    }

    static var current: DashboardPace {
        DashboardPace(
            thermalState: ProcessInfo.processInfo.thermalState,
            isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }
}

// When the dashboard keeps the screen on.
nonisolated enum DashboardAwakeRule {
    static func shouldHold(isDashboardPresented: Bool, isRideActive: Bool, scenePhase: ScenePhase) -> Bool {
        isDashboardPresented && isRideActive && scenePhase == .active
    }
}

// What large text sizes hide, in the design's order, because landscape has no spare height to grow into.
nonisolated struct DashboardTextFit: Equatable {
    static let textSizes = DynamicTypeSize.large ... DynamicTypeSize.xxxLarge

    let showsScaleDetails: Bool
    let showsRideTitle: Bool
    let showsHeart: Bool
    let showsStatTitles: Bool

    init(_ size: DynamicTypeSize) {
        showsScaleDetails = !size.isAccessibilitySize
        showsRideTitle = !size.isAccessibilitySize
        showsHeart = size < .accessibility4
        showsStatTitles = size < .accessibility4
    }
}
