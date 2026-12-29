import Observation
import RideActivity
import SwiftUI

// The chosen colour theme and title typeface, stored on this device only. Every themed glow follows `glow`, so all of them change together.
@MainActor
@Observable
final class ThemeStore {
    private(set) var theme: Theme
    private(set) var glow: ThemeGlow
    private(set) var typeface: DisplayTypeface

    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored var onTypefaceChange: () -> Void = {}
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
        let typeface = Self.storedTypeface(in: defaults)
        self.typeface = typeface
        SharedTypeface.save(typeface, to: shared)
    }

    static func storedTypeface(in defaults: UserDefaults) -> DisplayTypeface {
        defaults.string(forKey: SettingsKeys.displayTypeface).flatMap(DisplayTypeface.init(rawValue:)) ?? .system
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

    func select(_ typeface: DisplayTypeface) {
        guard typeface != self.typeface else { return }
        self.typeface = typeface
        defaults.set(typeface.rawValue, forKey: SettingsKeys.displayTypeface)
        SharedTypeface.save(typeface, to: shared)
        onTypefaceChange()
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
        content
            .environment(\.themeGlow, store?.glow ?? ThemeGlow(theme: .red))
            .onChange(of: store?.typeface ?? .system, initial: true) { _, typeface in
                CurrentTypeface.shared.typeface = typeface
            }
    }
}
