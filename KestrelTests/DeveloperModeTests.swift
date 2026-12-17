import BikeKit
import Foundation
import Testing
@testable import Kestrel

@MainActor
private final class RadioOnlyTransport: BikeTransport {
    var onEvent: ((BikeTransportEvent) -> Void)?
    var radioState: BikeRadioState
    private(set) var connects = 0
    private(set) var writes = 0

    init(radioState: BikeRadioState) {
        self.radioState = radioState
    }

    func activate() {}
    func startScan() {}
    func stopScan() {}
    func connect(_ peripheral: UUID) -> Bool {
        connects += 1
        return true
    }
    func retrieve(_ peripheral: UUID) -> Bool { true }
    func cancelConnection(_ peripheral: UUID) {}
    func discoverGATT(_ peripheral: UUID) {}
    func enableNotifications(_ peripheral: UUID, for characteristic: BikeCharacteristicID) {}
    func read(_ peripheral: UUID, _ characteristic: BikeCharacteristicID) {}
    func canSendWriteWithoutResponse(_ peripheral: UUID) -> Bool { true }
    func write(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, type: BikeWriteType, on peripheral: UUID) throws(BikeWriteError) {
        writes += 1
    }
}

private func freshDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "DeveloperModeTests.\(UUID().uuidString)"))
}

@MainActor
@Suite struct DeveloperModeTests {
    @Test func developerModeIsOffByDefault() throws {
        let mode = DeveloperMode(defaults: try freshDefaults())
        #expect(!mode.isOn)
    }

    @Test func aFreshInstallUsesTheRealBike() throws {
        let defaults = try freshDefaults()
        let mode = DeveloperMode(defaults: defaults)
        #expect(mode.enforceSource() == .real)
        #expect(defaults.string(forKey: SettingsKeys.bikeSource) == BikeSource.real.rawValue)
    }

    @Test func aStoredDemoChoiceIsPutBackToTheRealBikeWithoutDeveloperMode() throws {
        let defaults = try freshDefaults()
        defaults.set(BikeSource.mock.rawValue, forKey: SettingsKeys.bikeSource)
        let mode = DeveloperMode(defaults: defaults)
        #expect(mode.enforceSource() == .real)
        #expect(defaults.string(forKey: SettingsKeys.bikeSource) == BikeSource.real.rawValue)
    }

    @Test func turningOnIsRememberedAndKeepsTheDemoChoice() throws {
        let defaults = try freshDefaults()
        let mode = DeveloperMode(defaults: defaults)
        mode.turnOn()
        #expect(mode.isOn)
        #expect(DeveloperMode(defaults: defaults).isOn)
        defaults.set(BikeSource.mock.rawValue, forKey: SettingsKeys.bikeSource)
        #expect(mode.enforceSource() == .mock)
    }

    @Test func turningOffForcesTheRealBikeAtOnce() throws {
        let defaults = try freshDefaults()
        let mode = DeveloperMode(defaults: defaults)
        mode.turnOn()
        defaults.set(BikeSource.mock.rawValue, forKey: SettingsKeys.bikeSource)
        var required: [BikeSource] = []
        mode.onSourceRequired = { required.append($0) }
        mode.turnOff()
        #expect(!mode.isOn)
        #expect(!DeveloperMode(defaults: defaults).isOn)
        #expect(required == [.real])
        #expect(defaults.string(forKey: SettingsKeys.bikeSource) == BikeSource.real.rawValue)
    }

    @Test func sevenTapsTurnItOnThroughTheCounter() throws {
        let mode = DeveloperMode(defaults: try freshDefaults())
        var counter = DeveloperModeTapCounter()
        let now = Date.now
        for tap in 0..<7 {
            let result = counter.tap(at: now.addingTimeInterval(Double(tap) * 0.3), isOn: mode.isOn)
            #expect(mode.isOn == false)
            if result == .turnedOn {
                mode.turnOn()
            }
        }
        #expect(mode.isOn)
        #expect(counter.tap(at: now.addingTimeInterval(3), isOn: mode.isOn) == .alreadyOn)
    }
}

// The connection manager's own switch to demo data when there is no usable Bluetooth: ignored without
// Developer mode, applied with it. Nothing is written to the bike either way.
@MainActor
@Suite struct BikeSourceSwitchingTests {
    private func makeApp(developerModeOn: Bool) throws -> (KestrelBikeService, BikeConnectionManager, UserDefaults, RadioOnlyTransport, DeveloperMode) {
        let defaults = try freshDefaults()
        let mode = DeveloperMode(defaults: defaults)
        if developerModeOn {
            mode.turnOn()
        }
        let transport = RadioOnlyTransport(radioState: .poweredOn)
        let real = BLEBikeService(transport: transport, defaults: defaults, rememberedPeripheralKey: SettingsKeys.realBikePeripheral)
        let selector = KestrelBikeService(mock: MockBikeService(status: .disconnected), real: real, source: mode.enforceSource())
        let manager = BikeConnectionManager.make(for: selector, developerMode: mode, defaults: defaults)
        return (selector, manager, defaults, transport, mode)
    }

    @Test func withoutDeveloperModeNoBluetoothShowsTheRealStateInsteadOfDemoData() throws {
        let (selector, manager, defaults, transport, mode) = try makeApp(developerModeOn: false)
        selector.start()
        manager.start()
        transport.radioState = .unsupported
        transport.onEvent?(.radioStateChanged(.unsupported))
        #expect(!mode.isOn)
        #expect(selector.source == .real)
        #expect(defaults.string(forKey: SettingsKeys.bikeSource) == BikeSource.real.rawValue)
        #expect(manager.state == .unpaired)
        #expect(transport.writes == 0)
        selector.stop()
    }

    @Test func forgettingTheBikeStaysOnTheRealBikeWithoutDeveloperMode() throws {
        let (selector, manager, defaults, transport, mode) = try makeApp(developerModeOn: false)
        selector.start()
        manager.start()
        manager.forget()
        #expect(!mode.isOn)
        #expect(selector.source == .real)
        #expect(defaults.string(forKey: SettingsKeys.bikeSource) == BikeSource.real.rawValue)
        #expect(manager.state == .unpaired)
        #expect(transport.writes == 0)
        selector.stop()
    }

    @Test func developerModeKeepsTheFallbackToDemoData() throws {
        let (selector, manager, defaults, transport, mode) = try makeApp(developerModeOn: true)
        selector.start()
        manager.start()
        transport.radioState = .unsupported
        transport.onEvent?(.radioStateChanged(.unsupported))
        #expect(mode.isOn)
        #expect(selector.source == .mock)
        #expect(defaults.string(forKey: SettingsKeys.bikeSource) == BikeSource.mock.rawValue)
        #expect(manager.state == .demoData)
        #expect(transport.writes == 0)
        selector.stop()
    }
}

@Suite struct DeveloperModeConnectionTextTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func home(_ state: BikeConnectionManagerState) -> BikeConnectionText.Home {
        BikeConnectionText.home(state, status: .disconnected, lastKnown: nil, isStalled: false, now: now)
    }

    @Test func bluetoothOffUnauthorisedAndUnpairedArePlainStates() {
        #expect(home(.bluetoothOff).title == "Bluetooth is off")
        #expect(home(.bluetoothUnauthorized) == .init(title: "Bluetooth not allowed", detail: "Allow Bluetooth in Settings", isActive: false))
        #expect(home(.unpaired) == .init(title: "No bike paired yet", detail: "Pair your bike in Settings", isActive: false))
        #expect(BikeConnectionText.settings(.bluetoothOff, isStalled: false).status == "Bluetooth is off")
        #expect(BikeConnectionText.settings(.bluetoothUnauthorized, isStalled: false).note == "Allow Bluetooth for Kestrel in the Settings app.")
        #expect(BikeConnectionText.settings(.unpaired, isStalled: false).note?.hasPrefix("No bike paired yet.") == true)
    }

    @Test func pairedAndConnectingIsPlain() {
        #expect(home(.waitingForBike).title == "Waiting for the bike")
        #expect(home(.linking).title == "Connecting")
        #expect(BikeConnectionText.settings(.enablingNotify, isStalled: false) == .init(status: "Connecting", note: nil, isActive: false))
    }

    @Test func noRealStateMentionsDemoDataOrDeveloperTools() {
        let states: [BikeConnectionManagerState] = [
            .unpaired, .automaticOff, .bluetoothOff, .bluetoothUnauthorized, .bluetoothUnavailable, .waitingForBike,
            .linking, .discovering, .enablingNotify, .startingStream, .connectedNoData, .live,
            .bikeOff(since: now, cause: "CBError 7, the bike ended the connection", isIgnitionOff: false),
            .failed(reason: "Notify on 5501 was not confirmed within 20 sec.", step: .notify), .pausedByOwner,
        ]
        for state in states {
            let settings = BikeConnectionText.settings(state, isStalled: false)
            let text = [home(state).title, home(state).detail, settings.status, settings.note ?? ""].joined(separator: " ")
            #expect(!text.localizedCaseInsensitiveContains("demo"))
            #expect(!text.contains("Developer"))
            #expect(!text.contains("CBError"))
            #expect(!text.contains("5501"))
        }
    }

    @Test func causesAndCodesAreShownOnlyInDeveloperMode() {
        let failed = BikeConnectionManagerState.failed(reason: "Notify on 5501 was not confirmed within 20 sec.", step: .notify)
        let plain = BikeConnectionText.settings(failed, isStalled: false)
        #expect(plain.note == "Kestrel could not finish connecting to the bike and does not try again until you press Retry.")
        let detailed = BikeConnectionText.settings(failed, isStalled: false, showsDetails: true)
        #expect(detailed.note?.hasSuffix("Details: Enabling notify on 5501: Notify on 5501 was not confirmed within 20 sec.") == true)
    }
}
