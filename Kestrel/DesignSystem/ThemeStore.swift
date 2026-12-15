import Observation
import RideActivity
import SwiftUI

// The chosen colour theme, stored on this device only. Every themed glow follows `glow`, so all of them change together.
@MainActor
@Observable
final class ThemeStore {
    private(set) var theme: Theme
    private(set) var glow: ThemeGlow

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let shared: UserDefaults?
    @ObservationIgnored private let switchesInstantly: () -> Bool

    init(
        defaults: UserDefaults = .standard,
        shared: UserDefaults? = SharedTheme.defaults,
        switchesInstantly: @escaping () -> Bool = { UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled }
    ) {
        self.defaults = defaults
        self.shared = shared
        self.switchesInstantly = switchesInstantly
        let theme = Self.stored(in: defaults)
        self.theme = theme
        glow = ThemeGlow(theme: theme)
        SharedTheme.save(theme, to: shared)
    }

    static func stored(in defaults: UserDefaults) -> Theme {
        defaults.string(forKey: SettingsKeys.colorTheme).flatMap(Theme.init(rawValue:)) ?? .red
    }

    func toggle() {
        theme = theme.toggled
        glow = ThemeGlow(theme: theme, animation: switchesInstantly() ? nil : .easeInOut(duration: ThemeGlow.switchDuration))
        defaults.set(theme.rawValue, forKey: SettingsKeys.colorTheme)
        SharedTheme.save(theme, to: shared)
        onChange()
    }
}

extension View {
    // Put once at the root of the app; sheets and covers inherit it.
    func kestrelThemed() -> some View {
        modifier(ThemedRoot())
    }
}

private struct ThemedRoot: ViewModifier {
    @Environment(ThemeStore.self) private var store: ThemeStore?

    func body(content: Content) -> some View {
        content.environment(\.themeGlow, store?.glow ?? ThemeGlow(theme: .red))
    }
}
