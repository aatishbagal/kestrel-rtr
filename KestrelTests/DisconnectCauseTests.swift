import BikeKit
import Foundation
import SwiftUI
import Testing
@testable import Kestrel

@MainActor
private final class CountingTransport: BikeTransport {
    var onEvent: ((BikeTransportEvent) -> Void)?
    let radioState = BikeRadioState.poweredOn
    private(set) var cancels = 0

    func activate() {}
    func startScan() {}
    func stopScan() {}
    func connect(_ peripheral: UUID) -> Bool { true }
    func retrieve(_ peripheral: UUID) -> Bool { true }
    func cancelConnection(_ peripheral: UUID) { cancels += 1 }
    func discoverGATT(_ peripheral: UUID) {}
    func enableNotifications(_ peripheral: UUID, for characteristic: BikeCharacteristicID) {}
    func read(_ peripheral: UUID, _ characteristic: BikeCharacteristicID) {}
    func canSendWriteWithoutResponse(_ peripheral: UUID) -> Bool { true }
    func write(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, type: BikeWriteType, on peripheral: UUID) throws(BikeWriteError) {}
}

@MainActor
@Suite struct DisconnectCauseTests {
    private let bike = UUID()

    private func connectedSelector(_ transport: CountingTransport) -> KestrelBikeService {
        let real = BLEBikeService(transport: transport, defaults: UserDefaults(suiteName: "DisconnectCauseTests.\(UUID().uuidString)")!, rememberedPeripheralKey: "bike")
        let selector = KestrelBikeService(mock: MockBikeService(status: .disconnected), real: real, source: .real)
        selector.start()
        real.scan()
        transport.onEvent?(.discovered(BikeAdvertisement(id: bike, name: "TVS123456", rssi: -60)))
        real.connect(to: real.advertisements[0])
        transport.onEvent?(.connected(bike))
        transport.onEvent?(.discoveredGATT(bike, .success([
            BikeGATTService(uuid: BLEBikeService.n112Service, characteristics: [
                BikeGATTCharacteristic(uuid: BLEBikeService.notifyCharacteristic.characteristic, properties: .notify),
                BikeGATTCharacteristic(uuid: BikeWritePolicy.characteristic.characteristic, properties: .writeWithoutResponse),
            ]),
        ])))
        transport.onEvent?(.notifyStateChanged(bike, BLEBikeService.notifyCharacteristic, .success(true)))
        return selector
    }

    @Test func developerScreenLifecycleKeepsTheBikeConnected() {
        let transport = CountingTransport()
        let selector = connectedSelector(transport)
        for _ in 0..<3 {
            selector.real.logLifecycle("Developer screen disappeared")
            selector.real.logLifecycle("Developer screen appeared")
        }
        for phase in [ScenePhase.inactive, .background, .active] {
            selector.real.logLifecycle(KestrelApp.lifecycleNote(for: phase))
        }
        #expect(transport.cancels == 0)
        #expect(selector.real.phase == .connected)
        #expect(selector.real.isWriteTrialAvailable)
        #expect(selector.real.lastDisconnectCause == nil)
        selector.stop()
    }

    @Test func exportUsesTheCauseWording() throws {
        let transport = CountingTransport()
        let selector = connectedSelector(transport)
        selector.real.disconnect()
        selector.real.reconnect()
        transport.onEvent?(.connected(bike))
        transport.onEvent?(.discoveredGATT(bike, .success([
            BikeGATTService(uuid: BLEBikeService.n112Service, characteristics: [
                BikeGATTCharacteristic(uuid: BLEBikeService.notifyCharacteristic.characteristic, properties: .notify),
            ]),
        ])))
        transport.onEvent?(.notifyStateChanged(bike, BLEBikeService.notifyCharacteristic, .success(true)))
        selector.real.stopWriteTrial()

        let document = CaptureExport(entries: [], source: .real, trialSessions: selector.real.trialSessions).document
        #expect(document.writeTrial.map(\.disconnectReason) == ["Disconnected by you: Disconnect button", "Disconnected by you: Stop"])
        #expect(transport.cancels == 2)
        selector.stop()
    }

    @Test func sceneNotesNameEachPhase() {
        #expect(KestrelApp.lifecycleNote(for: .active) == "App active")
        #expect(KestrelApp.lifecycleNote(for: .inactive) == "App inactive")
        #expect(KestrelApp.lifecycleNote(for: .background) == "App in background")
    }
}

@MainActor
@Suite struct ScreenAwakeHoldTests {
    @Test func holdsOnlyWhileConnectedOnScreenInTheForeground() {
        #expect(ScreenAwakeHold.shouldHold(isOnScreen: true, scenePhase: .active, source: .real, phase: .connected))
        #expect(!ScreenAwakeHold.shouldHold(isOnScreen: false, scenePhase: .active, source: .real, phase: .connected))
        #expect(!ScreenAwakeHold.shouldHold(isOnScreen: true, scenePhase: .inactive, source: .real, phase: .connected))
        #expect(!ScreenAwakeHold.shouldHold(isOnScreen: true, scenePhase: .background, source: .real, phase: .connected))
        #expect(!ScreenAwakeHold.shouldHold(isOnScreen: true, scenePhase: .active, source: .mock, phase: .connected))
        for phase in [BLEBikeService.Phase.idle, .connecting, .discovering, .enablingNotifications] {
            #expect(!ScreenAwakeHold.shouldHold(isOnScreen: true, scenePhase: .active, source: .real, phase: phase))
        }
    }

    @Test func restoresTheIdleTimerAsItFoundIt() {
        var disabled = false
        var writes: [Bool] = []
        let hold = ScreenAwakeHold(readIdleTimerDisabled: { disabled }, writeIdleTimerDisabled: { disabled = $0; writes.append($0) })
        hold.update(holding: true)
        hold.update(holding: true)
        #expect(disabled)
        #expect(hold.isHolding)
        hold.update(holding: false)
        hold.update(holding: false)
        #expect(!disabled)
        #expect(!hold.isHolding)
        #expect(writes == [true, false])

        disabled = true
        hold.update(holding: true)
        hold.update(holding: false)
        #expect(disabled)
    }
}
