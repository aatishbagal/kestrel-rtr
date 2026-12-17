import BikeKit
import Foundation
import Observation

// Whether Developer mode is on. Off by default and stored on this device only. Turned on from About (seven
// taps on the version row) and off from the Developer group in Settings; turning it off hides every
// development and demo feature at once and puts Kestrel back on the real bike.
@MainActor
@Observable
final class DeveloperMode {
    private(set) var isOn: Bool

    // Set by the app: moves the bike service and the connection manager to the given source.
    @ObservationIgnored var onSourceRequired: ((BikeSource) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: SettingsKeys.developerMode)
    }

    var storedSource: BikeSource? {
        defaults.string(forKey: SettingsKeys.bikeSource).flatMap(BikeSource.init(rawValue:))
    }

    // The source Kestrel may use now. Also writes it back, so every view reading the stored choice agrees.
    @discardableResult
    func enforceSource() -> BikeSource {
        let source = BikeSourceRule.effective(stored: storedSource, isDeveloperModeOn: isOn)
        if storedSource != source {
            defaults.set(source.rawValue, forKey: SettingsKeys.bikeSource)
        }
        return source
    }

    func turnOn() {
        guard !isOn else { return }
        isOn = true
        defaults.set(true, forKey: SettingsKeys.developerMode)
    }

    func turnOff() {
        guard isOn else { return }
        isOn = false
        defaults.set(false, forKey: SettingsKeys.developerMode)
        onSourceRequired?(enforceSource())
    }

    func allowsAutomaticSwitch(to source: BikeSource) -> Bool {
        BikeSourceRule.allowsAutomaticSwitch(to: source, isDeveloperModeOn: isOn)
    }
}
