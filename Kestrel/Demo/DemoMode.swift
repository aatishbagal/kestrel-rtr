import Foundation
import Observation

// Whether demo mode is on: Kestrel with a simulated bike and sample data, for trying it without a bike. Only
// this switch is stored; the sample data is made again each time. Not the same as Developer mode's demo data,
// which swaps the bike alone and keeps the rider's own records on screen.
@MainActor
@Observable
final class DemoMode {
    private(set) var isOn: Bool

    // Set by AppSession: moves the whole app to the demo services or back to the rider's own.
    @ObservationIgnored var onChange: ((Bool) -> Void)?
    // Set by AppSession: why demo mode cannot start now, such as a ride that is recording.
    @ObservationIgnored var obstacle: () -> String? = { nil }
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: SettingsKeys.demoMode)
    }

    func enter() {
        guard !isOn, obstacle() == nil else { return }
        set(true)
    }

    func exit() {
        guard isOn else { return }
        set(false)
    }

    private func set(_ isOn: Bool) {
        self.isOn = isOn
        defaults.set(isOn, forKey: SettingsKeys.demoMode)
        onChange?(isOn)
    }
}
