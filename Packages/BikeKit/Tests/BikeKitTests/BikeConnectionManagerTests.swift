import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

private let launch = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 18, minute: 5, second: 0))!
private let approvedRecords: [[UInt8]] = [
    [0x56, 0x4B, 0x65, 0x73, 0x74, 0x72, 0x65, 0x6C, 0x24],
    [0x58, 0x00, 0x04, 0x00, 0x00, 0x00],
    [0x58, 0x00, 0x04, 0x00, 0x00, 0x00],
    [0x58, 0x00, 0x04, 0x00, 0x00, 0x00],
    [0x57, 0x11],
    [0x48, 0x06, 0x05, 0x01],
]
private let ignitionOff = BikeTransportError(message: "CBErrorDomain 6: The connection has timed out unexpectedly.", isConnectionTimeout: true, cbErrorCode: 6)
private let bikeEnded = BikeTransportError(message: "CBErrorDomain 7: The specified device has disconnected from us.", cbErrorCode: 7)
private let snapshot: [UInt8] = [0x54, 0x00, 0x4F, 0x00, 0x10, 0x00, 0x00, 0x46, 0x05]

@MainActor
private final class ManagerHarness {
    let transport = FakeTransport()
    let clock = FakeClock(now: launch)
    let defaults: UserDefaults
    let settings = BikeConnectionSettings.standard
    let service: BLEBikeService
    let manager: BikeConnectionManager
    private(set) var selectedSources: [BikeSource] = []
    private(set) var statuses: [BikeConnectionState] = []
    private var statusTask: Task<Void, Never>?

    init(
        paired: Bool = true,
        source: BikeSource = .real,
        radio: BikeRadioState = .poweredOn,
        knowsBike: Bool = true,
        sequenceRanOnLink: Bool = false,
        connectsAutomatically: Bool? = nil,
        starts: Bool = true
    ) {
        let suite = "BikeConnectionManagerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: OpeningSequenceSettings.standard.runsAfterConnectingKey)
        defaults.set(250, forKey: OpeningSequenceSettings.standard.gapKey)
        if paired {
            defaults.set(bikeID.uuidString, forKey: "bike")
            defaults.set(true, forKey: settings.pairedKey)
        }
        if let connectsAutomatically {
            defaults.set(connectsAutomatically, forKey: settings.connectsAutomaticallyKey)
        }
        defaults.set(sequenceRanOnLink, forKey: settings.sequenceRanOnLinkKey)
        transport.radioState = radio
        transport.knownPeripherals = knowsBike ? [bikeID] : []
        service = BLEBikeService(transport: transport, defaults: defaults, rememberedPeripheralKey: "bike", clock: clock.bikeClock)
        manager = BikeConnectionManager(service: service, source: source, defaults: defaults, settings: settings, clock: clock.bikeClock)
        manager.onSelectSource = { [weak self] source in
            self?.selectedSources.append(source)
            self?.manager.sourceChanged(to: source)
        }
        let updates = service.statusUpdates()
        statusTask = Task { [weak self] in
            for await status in updates {
                self?.statuses.append(status.connection)
            }
        }
        if starts {
            if source == .real {
                service.start()
            }
            manager.start()
        }
    }

    var connects: Int {
        transport.commands.filter { if case .connect = $0 { true } else { false } }.count
    }

    var cancels: Int {
        transport.commands.filter { if case .cancelConnection = $0 { true } else { false } }.count
    }

    var discoveries: Int {
        transport.commands.filter { if case .discoverGATT = $0 { true } else { false } }.count
    }

    func linkUp() {
        transport.send(.connected(bikeID))
        transport.send(.discoveredGATT(bikeID, .success(gatt)))
        transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
    }

    func linkUpWithoutNotify() {
        transport.send(.connected(bikeID))
        transport.send(.discoveredGATT(bikeID, .success(gatt)))
    }

    func goLive() async {
        linkUp()
        await clock.advance(by: .seconds(2))
        transport.send(.valueUpdated(bikeID, notifyID, .success(snapshot)))
        await clock.settle()
    }

    func cycleIgnition() async {
        await goLive()
        transport.send(.disconnected(bikeID, ignitionOff))
        await clock.advance(by: BikeConnectionManager.minimumReconnectDelay)
    }
}

private func isFailed(_ state: BikeConnectionManagerState, at step: BikeConnectionStep) -> Bool {
    if case .failed(_, let failedStep) = state { failedStep == step } else { false }
}

@MainActor
@Suite struct BikeConnectionManagerTests {
    @Test func unpairedDoesNothing() async {
        let harness = ManagerHarness(paired: false)
        await harness.clock.advance(by: .seconds(60))
        #expect(harness.manager.state == .unpaired)
        #expect(harness.connects == 0)
        #expect(!harness.transport.commands.contains { if case .retrieve = $0 { true } else { false } })
        #expect(harness.transport.writes.isEmpty)
    }

    @Test func pairingStoresTheIdentifierOnlyAfterTheSequenceAndSelectsTheRealBike() async {
        let harness = ManagerHarness(paired: false, source: .mock)
        #expect(harness.manager.state == .demoData)
        #expect(!harness.transport.commands.contains(.activate))

        harness.manager.startPairing()
        #expect(harness.transport.commands.contains(.activate))
        #expect(harness.transport.commands.contains(.startScan))
        harness.transport.send(.discovered(BikeAdvertisement(id: bikeID, name: "TVS123456", rssi: -55)))
        #expect(harness.service.advertisements.count == 1)

        harness.manager.pair(with: harness.service.advertisements[0])
        #expect(harness.manager.pairing == .connecting)
        harness.linkUp()
        #expect(harness.manager.pairing == .sendingOpeningSequence)
        #expect(harness.defaults.string(forKey: "bike") == nil)
        #expect(!harness.defaults.bool(forKey: harness.settings.pairedKey))

        await harness.clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.map(\.bytes) == approvedRecords)
        #expect(harness.manager.pairing == .paired)
        #expect(harness.defaults.string(forKey: "bike") == bikeID.uuidString)
        #expect(harness.defaults.bool(forKey: harness.settings.pairedKey))
        #expect(harness.defaults.bool(forKey: harness.settings.connectsAutomaticallyKey))
        #expect(harness.selectedSources == [.real])
        #expect(harness.service.connectionMode == .automatic)

        harness.manager.endPairing()
        #expect(harness.manager.pairing == nil)
        #expect(harness.service.phase == .connected)
        #expect(harness.connects == 1)
    }

    @Test func rePairingReplacesTheStoredIdentifier() async {
        let other = UUID()
        let harness = ManagerHarness()
        harness.transport.knownPeripherals = [bikeID, other]
        #expect(harness.service.phase == .waitingForBike)
        harness.manager.startPairing()
        #expect(harness.service.phase == .idle)
        #expect(harness.cancels == 1)
        harness.transport.send(.discovered(BikeAdvertisement(id: other, name: "TVS654321", rssi: -50)))
        harness.manager.pair(with: harness.service.advertisements[0])
        harness.transport.send(.connected(other))
        harness.transport.send(.discoveredGATT(other, .success(gatt)))
        harness.transport.send(.notifyStateChanged(other, notifyID, .success(true)))
        await harness.clock.advance(by: .seconds(5))
        #expect(harness.defaults.string(forKey: "bike") == other.uuidString)
        harness.manager.endPairing()
    }

    @Test func cancellingPairingStoresNothingAndStopsTheRadioForDemoData() async {
        let harness = ManagerHarness(paired: false, source: .mock)
        harness.manager.startPairing()
        harness.transport.send(.discovered(BikeAdvertisement(id: bikeID, name: "TVS123456", rssi: -55)))
        harness.manager.pair(with: harness.service.advertisements[0])
        harness.transport.send(.connected(bikeID))
        harness.manager.endPairing()
        #expect(harness.cancels == 1)
        #expect(harness.defaults.string(forKey: "bike") == nil)
        #expect(!harness.service.isActive)
        #expect(harness.manager.state == .demoData)
        await harness.clock.advance(by: .seconds(30))
        #expect(harness.transport.writes.isEmpty)
    }

    @Test func issuesOnePendingRequestWhenPairedEnabledAndPoweredOn() async {
        let harness = ManagerHarness()
        #expect(harness.manager.state == .waitingForBike)
        #expect(harness.manager.hasPendingRequest)
        #expect(harness.connects == 1)
        #expect(harness.transport.commands.contains(.retrieve(bikeID)))
        harness.manager.connectsAutomaticallyChanged()
        harness.manager.sourceChanged(to: .real)
        harness.transport.send(.radioStateChanged(.poweredOn))
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
        #expect(harness.manager.state == .waitingForBike)
        #expect(harness.statuses.allSatisfy { $0 == .disconnected })
    }

    @Test func bluetoothOffAndUnauthorizedWaitWithoutARequest() async {
        let harness = ManagerHarness(radio: .poweredOff)
        #expect(harness.manager.state == .bluetoothOff)
        #expect(harness.connects == 0)
        harness.transport.send(.radioStateChanged(.unauthorized))
        #expect(harness.manager.state == .bluetoothUnauthorized)
        #expect(harness.connects == 0)
        harness.transport.send(.radioStateChanged(.poweredOn))
        #expect(harness.manager.state == .waitingForBike)
        #expect(harness.connects == 1)
    }

    @Test func turningBluetoothOffWhileLiveWaitsForItThenTheDelay() async {
        let harness = ManagerHarness()
        await harness.goLive()
        harness.transport.send(.radioStateChanged(.poweredOff))
        #expect(harness.manager.state == .bluetoothOff)
        harness.transport.send(.radioStateChanged(.poweredOn))
        #expect(harness.connects == 1)
        await harness.clock.advance(by: BikeConnectionManager.minimumReconnectDelay)
        #expect(harness.connects == 2)
    }

    @Test func connectsDiscoversEnablesNotifyAndRunsTheSequenceOnceWithTheToggleOff() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        #expect(harness.manager.state == .discovering)
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        #expect(harness.manager.state == .enablingNotify)
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        #expect(harness.manager.state == .startingStream)
        await harness.clock.advance(by: .seconds(2))
        #expect(harness.transport.writes.map(\.bytes) == approvedRecords)
        #expect(harness.transport.writes.allSatisfy { $0.characteristic == BikeWritePolicy.characteristic })
        #expect(!harness.transport.writes.contains { $0.bytes.first == 0x4D || $0.bytes == N112Builders.keepAlive || $0.bytes == [0x57, 0xFF] })
        #expect(harness.service.openSession?.openingSequence?.trigger == .automatic)
        harness.transport.send(.valueUpdated(bikeID, notifyID, .success(snapshot)))
        await harness.clock.settle()
        #expect(harness.manager.state == .live)
        await harness.clock.advance(by: .seconds(60))
        #expect(harness.transport.writes.count == approvedRecords.count)
        #expect(harness.service.openingSequenceRefusal != nil)
    }

    @Test func noRecordAfterStartShowsConnectedNoDataAndResendsNothing() async throws {
        let harness = ManagerHarness()
        harness.linkUp()
        await harness.clock.advance(by: .seconds(2))
        let startSentAt = try #require(harness.service.streamHealth?.startSentAt)
        let untilNotice = BikeConnectionManager.noDataTimeout.timeInterval - harness.clock.now.timeIntervalSince(startSentAt)
        await harness.clock.advance(by: .milliseconds(Int(untilNotice * 1000) - 100))
        #expect(harness.manager.state == .startingStream)
        await harness.clock.advance(by: .milliseconds(100))
        #expect(harness.manager.state == .connectedNoData)
        await harness.clock.advance(by: .seconds(60))
        #expect(harness.transport.writes.count == approvedRecords.count)
        #expect(harness.manager.state == .connectedNoData)
    }

    @Test func setupMustFinishWithinTheNormalTimeoutWhenNothingPointsToPairing() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        await harness.clock.advance(by: .seconds(19))
        #expect(harness.manager.state == .discovering)
        #expect(!harness.manager.showsPairingPrompt)
        await harness.clock.advance(by: .seconds(1))
        #expect(isFailed(harness.manager.state, at: .discovery))
        if case .failed(let reason, _) = harness.manager.state {
            #expect(reason == "Notify on 5501 was not confirmed within \(BikeConnectionManager.notifyTimeout.formatted(.units(allowed: [.seconds])))")
        }
        #expect(harness.cancels == 1)
        await harness.clock.advance(by: .seconds(120))
        #expect(harness.connects == 1)
        #expect(harness.transport.writes.isEmpty)
    }

    @Test func ignitionOffIsBikeOffAndTheRequestIsReissuedAfterTheDelayOnlyOnce() async {
        let harness = ManagerHarness()
        await harness.goLive()
        harness.transport.send(.disconnected(bikeID, ignitionOff))
        guard case .bikeOff(let since, _, let isIgnitionOff) = harness.manager.state else {
            Issue.record("expected bikeOff, got \(harness.manager.state)")
            return
        }
        #expect(isIgnitionOff)
        #expect(since == harness.clock.now)
        #expect(harness.manager.state.summary == "bike off")
        #expect(harness.service.failure == nil)
        #expect(harness.connects == 1)
        await harness.clock.advance(by: .milliseconds(4_900))
        #expect(harness.connects == 1)
        await harness.clock.advance(by: .milliseconds(100))
        #expect(harness.connects == 2)
        #expect(harness.manager.hasPendingRequest)
        if case .bikeOff = harness.manager.state {} else { Issue.record("expected bikeOff while waiting, got \(harness.manager.state)") }
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 2)
    }

    @Test func anotherEndingAfterLiveTakesTheSamePathWithItsCause() async {
        let harness = ManagerHarness()
        await harness.goLive()
        harness.transport.send(.disconnected(bikeID, bikeEnded))
        guard case .bikeOff(_, let cause, let isIgnitionOff) = harness.manager.state else {
            Issue.record("expected bikeOff, got \(harness.manager.state)")
            return
        }
        #expect(!isIgnitionOff)
        #expect(cause == "CBError 7, the bike ended the connection")
        await harness.clock.advance(by: BikeConnectionManager.minimumReconnectDelay)
        #expect(harness.connects == 2)
    }

    @Test func theSecondConnectionRunsTheSequenceAgainOnce() async {
        let harness = ManagerHarness()
        await harness.cycleIgnition()
        await harness.goLive()
        #expect(harness.transport.writes.map(\.bytes).count == approvedRecords.count * 2)
        #expect(harness.manager.state == .live)
    }

    @Test func aRefusedConnectStopsWithAReasonAndNoRetry() async {
        let harness = ManagerHarness(knowsBike: false)
        #expect(isFailed(harness.manager.state, at: .connect))
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.transport.commands.filter { $0 == .retrieve(bikeID) }.count == 1)
        harness.transport.knownPeripherals = [bikeID]
        harness.manager.retry()
        #expect(harness.connects == 1)
        #expect(harness.manager.state == .waitingForBike)
    }

    @Test func aFailedConnectFromIOSStopsWithAReason() async {
        let harness = ManagerHarness()
        harness.transport.send(.failedToConnect(bikeID, BikeTransportError(message: "CBErrorDomain 15: Encryption timed out.", cbErrorCode: 15)))
        #expect(isFailed(harness.manager.state, at: .connect))
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
    }

    @Test func aDiscoveryFailureStopsWithAReasonAndNoRetry() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .failure(BikeTransportError(message: "CBATTErrorDomain 14: Unlikely error."))))
        #expect(isFailed(harness.manager.state, at: .discovery))
        #expect(harness.cancels == 1)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
        harness.manager.retry()
        #expect(harness.connects == 2)
    }

    @Test func aNotifyFailureStopsWithAReasonAndNoRetry() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .failure(BikeTransportError(message: "CBATTErrorDomain 3: Writing is not permitted."))))
        #expect(isFailed(harness.manager.state, at: .notify))
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
    }

    @Test func aSequenceWriteFailureStopsDisconnectsAndDoesNotRetry() async {
        let harness = ManagerHarness()
        harness.transport.isReadyToWrite = false
        harness.linkUp()
        await harness.clock.advance(by: .seconds(2))
        #expect(isFailed(harness.manager.state, at: .openingSequence))
        #expect(harness.transport.writes.isEmpty)
        #expect(harness.cancels == 1)
        #expect(harness.service.phase == .idle)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
        harness.manager.connectsAutomaticallyChanged()
        #expect(harness.connects == 2)
    }

    @Test func aLinkEndBeforeSetupFinishedIsAFailureNotARetryLoop() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.disconnected(bikeID, bikeEnded))
        #expect(isFailed(harness.manager.state, at: .discovery))
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
    }

    @Test func developerDisconnectPausesAndOnlyTheOwnerResumes() async {
        let harness = ManagerHarness()
        harness.service.disconnect()
        #expect(harness.manager.state == .pausedByOwner)
        #expect(harness.cancels == 1)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
        harness.manager.resume()
        #expect(harness.connects == 2)
        #expect(harness.manager.state == .waitingForBike)
    }

    @Test func developerStopWhileLivePausesToo() async {
        let harness = ManagerHarness()
        await harness.goLive()
        harness.service.stopWriteTrial()
        #expect(harness.manager.state == .pausedByOwner)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
        harness.defaults.set(false, forKey: harness.settings.connectsAutomaticallyKey)
        harness.manager.connectsAutomaticallyChanged()
        harness.defaults.set(true, forKey: harness.settings.connectsAutomaticallyKey)
        harness.manager.connectsAutomaticallyChanged()
        #expect(harness.connects == 2)
    }

    @Test func aManualConnectionWhilePausedNeverSendsTheSequenceTwice() async {
        let harness = ManagerHarness()
        harness.service.disconnect()
        harness.defaults.set(true, forKey: OpeningSequenceSettings.standard.runsAfterConnectingKey)
        harness.service.reconnect()
        harness.linkUp()
        await harness.clock.advance(by: .seconds(2))
        #expect(harness.transport.writes.map(\.bytes) == approvedRecords)
        #expect(harness.service.connectionMode == .manual)
        if let plan = OpeningSequencePlan(gapMilliseconds: 250, at: harness.clock.now) {
            harness.service.runOpeningSequence(plan)
        }
        await harness.clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.count == approvedRecords.count)
        harness.service.disconnect()
        #expect(harness.manager.state == .pausedByOwner)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 2)
    }

    @Test func turningAutomaticConnectingOffCancelsThePendingRequest() async {
        let harness = ManagerHarness()
        harness.defaults.set(false, forKey: harness.settings.connectsAutomaticallyKey)
        harness.manager.connectsAutomaticallyChanged()
        #expect(harness.cancels == 1)
        #expect(harness.manager.state == .automaticOff)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
    }

    @Test func switchingToMockCancelsEverything() async {
        let harness = ManagerHarness(starts: false)
        let selector = BikeServiceSelector(mock: MockBikeService(), real: harness.service, source: .real)
        selector.start()
        harness.manager.start()
        await harness.goLive()
        selector.select(.mock)
        harness.manager.sourceChanged(to: .mock)
        #expect(harness.cancels == 1)
        #expect(harness.service.lastDisconnectCause == .sourceSwitched(to: .mock))
        #expect(harness.manager.state == .demoData)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
        selector.stop()
    }

    @Test func forgettingTheBikeCancelsAndReturnsToDemoData() async {
        let harness = ManagerHarness()
        harness.manager.forget()
        #expect(harness.cancels == 1)
        #expect(harness.defaults.string(forKey: "bike") == nil)
        #expect(harness.manager.state == .demoData)
        #expect(harness.selectedSources == [.mock])
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
    }

    @Test func restorationWithAConnectedLinkRediscoversAndDoesNotResendTheSequence() async {
        let harness = ManagerHarness(radio: .unknown, sequenceRanOnLink: true)
        harness.transport.send(.restored([BikeRestoredPeripheral(id: bikeID, state: .connected)]))
        #expect(harness.discoveries == 0)
        harness.transport.send(.radioStateChanged(.poweredOn))
        #expect(harness.connects == 0)
        #expect(harness.discoveries == 1)
        #expect(harness.manager.state == .discovering)
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        await harness.clock.advance(by: .seconds(2))
        #expect(harness.transport.writes.isEmpty)
        harness.transport.send(.valueUpdated(bikeID, notifyID, .success(snapshot)))
        await harness.clock.settle()
        #expect(harness.manager.state == .live)
        #expect(harness.manager.timings.last?.kind == .restored)
    }

    @Test func restorationWithAFreshLinkRunsTheSequence() async {
        let harness = ManagerHarness(radio: .unknown, sequenceRanOnLink: false)
        harness.transport.send(.restored([BikeRestoredPeripheral(id: bikeID, state: .connected)]))
        harness.transport.send(.radioStateChanged(.poweredOn))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        await harness.clock.advance(by: .seconds(2))
        #expect(harness.transport.writes.map(\.bytes) == approvedRecords)
        #expect(harness.defaults.bool(forKey: harness.settings.sequenceRanOnLinkKey))
        harness.transport.send(.disconnected(bikeID, ignitionOff))
        #expect(!harness.defaults.bool(forKey: harness.settings.sequenceRanOnLinkKey))
    }

    @Test func restorationWithAPendingRequestKeepsItWithoutASecondOne() async {
        let harness = ManagerHarness(radio: .unknown)
        harness.transport.send(.restored([BikeRestoredPeripheral(id: bikeID, state: .connecting)]))
        harness.transport.send(.radioStateChanged(.poweredOn))
        #expect(harness.connects == 0)
        #expect(harness.manager.hasPendingRequest)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 0)
    }

    @Test func restorationWithNoLinkResumesTheRequest() async {
        let harness = ManagerHarness(radio: .unknown)
        harness.transport.send(.restored([]))
        harness.transport.send(.radioStateChanged(.poweredOn))
        #expect(harness.connects == 1)
        #expect(harness.manager.state == .waitingForBike)
    }

    @Test func restorationOfAnotherPeripheralCancelsIt() async {
        let other = UUID()
        let harness = ManagerHarness(radio: .unknown)
        harness.transport.send(.restored([BikeRestoredPeripheral(id: other, state: .connected)]))
        harness.transport.send(.radioStateChanged(.poweredOn))
        #expect(harness.transport.commands.contains(.cancelConnection(other)))
        #expect(harness.connects == 1)
    }

    @Test func consumersSeeOneDisconnectPerIgnitionCycle() async {
        let harness = ManagerHarness()
        await harness.cycleIgnition()
        await harness.clock.advance(by: .seconds(600))
        await harness.cycleIgnition()
        await harness.clock.advance(by: .seconds(600))
        let transitions = zip(harness.statuses, harness.statuses.dropFirst()).filter { $0 == .connected && $1 == .disconnected }
        #expect(transitions.count == 2)
        #expect(harness.connects == 3)
        #expect(harness.statuses.last == .disconnected)
    }

    @Test func aStallIsANoticeOnly() async {
        let harness = ManagerHarness()
        await harness.goLive()
        await harness.clock.advance(by: .seconds(4))
        #expect(harness.manager.isStreamStalled)
        #expect(harness.manager.state == .live)
        #expect(harness.service.phase == .connected)
        #expect(harness.transport.writes.count == approvedRecords.count)
    }

    @Test func historyAndTimingsAreRecordedWithoutIdentifiers() async {
        let harness = ManagerHarness()
        await harness.goLive()
        harness.transport.send(.disconnected(bikeID, ignitionOff))
        let timing = harness.manager.timings.first
        #expect(timing?.kind == .automatic)
        #expect(timing?.linkedAt != nil)
        #expect(timing?.discoveredAt != nil)
        #expect(timing?.notifyAt != nil)
        #expect(timing?.startSentAt != nil)
        #expect(timing?.firstRecordAt != nil)
        #expect(timing?.endedAt != nil)
        let states = harness.manager.history.map(\.state.summary)
        #expect(states.contains("waiting for the bike"))
        #expect(states.contains("live"))
        #expect(states.contains("bike off"))
        let text = harness.manager.history.map(\.cause).joined() + (timing?.endNote ?? "")
        #expect(!text.contains(bikeID.uuidString))
    }

    @Test func unsupportedBluetoothFallsBackToDemoData() async {
        let harness = ManagerHarness(radio: .unknown)
        harness.transport.send(.radioStateChanged(.unsupported))
        #expect(harness.selectedSources == [.mock])
        #expect(harness.manager.state == .demoData)
        #expect(harness.connects == 0)
    }

    @Test func switchingToRealWithUnsupportedBluetoothFallsBackToDemoData() async {
        let harness = ManagerHarness(paired: false, source: .mock, radio: .unsupported)
        harness.service.start()
        harness.manager.sourceChanged(to: .real)
        #expect(harness.selectedSources == [.mock])
        #expect(harness.manager.state == .demoData)
        #expect(harness.connects == 0)
    }
}

@MainActor
@Suite struct PairingLeftToIOSTests {
    private func failureReason(_ state: BikeConnectionManagerState) -> String? {
        if case .failed(let reason, _) = state { reason } else { nil }
    }

    @Test func theLineAppearsAfterTheNamedDelayAndGoesWhenNotifyIsConfirmed() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        await harness.clock.advance(by: BikeConnectionManager.pairingPromptDelay - .milliseconds(100))
        #expect(!harness.manager.showsPairingPrompt)
        await harness.clock.advance(by: .milliseconds(100))
        #expect(harness.manager.showsPairingPrompt)
        #expect(harness.manager.state == .enablingNotify)
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        #expect(!harness.manager.showsPairingPrompt)
        await harness.clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.map(\.bytes) == approvedRecords)
    }

    @Test func theLineAppearsAtOnceWhenTheAppGoesInactiveDuringSetup() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.manager.appActivityChanged(.inactive)
        #expect(harness.manager.showsPairingPrompt)
        harness.manager.appActivityChanged(.active)
        #expect(harness.manager.showsPairingPrompt)
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        #expect(!harness.manager.showsPairingPrompt)
    }

    @Test func theLineGoesWhenSetupEnds() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.manager.appActivityChanged(.inactive)
        #expect(harness.manager.showsPairingPrompt)
        harness.transport.send(.disconnected(bikeID, bikeEnded))
        #expect(!harness.manager.showsPairingPrompt)
    }

    @Test func inactivityOutsideSetupShowsNothing() async {
        let harness = ManagerHarness()
        harness.manager.appActivityChanged(.background)
        #expect(!harness.manager.showsPairingPrompt)
        harness.manager.appActivityChanged(.active)
        await harness.goLive()
        harness.manager.appActivityChanged(.inactive)
        #expect(!harness.manager.showsPairingPrompt)
        #expect(harness.manager.state == .live)
    }

    @Test func inactivityDuringSetupExtendsTheLimitFromLinkUp() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        harness.manager.appActivityChanged(.inactive)
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        await harness.clock.advance(by: .seconds(59))
        #expect(harness.manager.state == .enablingNotify)
        #expect(harness.cancels == 0)
        await harness.clock.advance(by: .seconds(1))
        #expect(isFailed(harness.manager.state, at: .notify))
        #expect(failureReason(harness.manager.state) == "The pairing process was not completed within \(BikeConnectionManager.pairingNotifyTimeout.formatted(.units(allowed: [.seconds])))")
        #expect(!harness.manager.showsPairingPrompt)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
        #expect(harness.transport.writes.isEmpty)
    }

    @Test func anAppAlreadyInTheBackgroundAtLinkUpGetsTheLongerLimit() async {
        let harness = ManagerHarness()
        harness.manager.appActivityChanged(.background)
        harness.transport.send(.connected(bikeID))
        #expect(harness.manager.showsPairingPrompt)
        await harness.clock.advance(by: .seconds(30))
        #expect(harness.manager.state == .discovering)
        await harness.clock.advance(by: .seconds(30))
        #expect(isFailed(harness.manager.state, at: .discovery))
    }

    @Test func pairingAlwaysAllowsTheLongerLimit() async {
        let harness = ManagerHarness(paired: false, source: .mock)
        harness.manager.startPairing()
        harness.transport.send(.discovered(BikeAdvertisement(id: bikeID, name: "TVS123456", rssi: -55)))
        harness.manager.pair(with: harness.service.advertisements[0])
        harness.transport.send(.connected(bikeID))
        await harness.clock.advance(by: .seconds(59))
        #expect(harness.manager.pairing == .settingUp)
        #expect(!harness.manager.showsPairingPrompt)
        await harness.clock.advance(by: .seconds(1))
        #expect(harness.manager.pairing == .failed("The pairing process was not completed within \(BikeConnectionManager.pairingNotifyTimeout.formatted(.units(allowed: [.seconds])))."))
        #expect(harness.defaults.string(forKey: "bike") == nil)
        #expect(harness.transport.writes.isEmpty)
    }

    @Test func aPairingCodeTypedWithinTheLongerLimitPairs() async {
        let harness = ManagerHarness(paired: false, source: .mock)
        harness.manager.startPairing()
        harness.transport.send(.discovered(BikeAdvertisement(id: bikeID, name: "TVS123456", rssi: -55)))
        harness.manager.pair(with: harness.service.advertisements[0])
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.manager.appActivityChanged(.inactive)
        #expect(harness.manager.showsPairingPrompt)
        await harness.clock.advance(by: .seconds(40))
        harness.manager.appActivityChanged(.active)
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        #expect(!harness.manager.showsPairingPrompt)
        await harness.clock.advance(by: .seconds(5))
        #expect(harness.manager.pairing == .paired)
        #expect(harness.transport.writes.map(\.bytes) == approvedRecords)
        #expect(!harness.transport.writes.contains { $0.bytes.first == 0x4D })
    }

    @Test func aPairingErrorStopsWithThePlainWordingAndNoRetry() async {
        let harness = ManagerHarness()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.manager.appActivityChanged(.inactive)
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .failure(BikeTransportError(message: "CBATTErrorDomain 5: Authentication is insufficient.", requiresPairing: true))))
        harness.manager.appActivityChanged(.active)
        #expect(isFailed(harness.manager.state, at: .notify))
        #expect(failureReason(harness.manager.state) == BLEBikeService.pairingNeededMessage)
        #expect(BLEBikeService.pairingNeededMessage == "The bike needs to be paired. Enter the number shown on the bike's display when iOS asks.")
        #expect(!harness.manager.showsPairingPrompt)
        #expect(harness.cancels == 1)
        await harness.clock.advance(by: .seconds(600))
        #expect(harness.connects == 1)
        #expect(harness.transport.writes.isEmpty)
    }

    @Test func aPairingErrorWhilePairingSaysTheSame() async {
        let harness = ManagerHarness(paired: false, source: .mock)
        harness.manager.startPairing()
        harness.transport.send(.discovered(BikeAdvertisement(id: bikeID, name: "TVS123456", rssi: -55)))
        harness.manager.pair(with: harness.service.advertisements[0])
        harness.linkUpWithoutNotify()
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .failure(BikeTransportError(message: "CBATTErrorDomain 15: Encryption is insufficient.", requiresPairing: true))))
        #expect(harness.manager.pairing == .failed(BLEBikeService.pairingNeededMessage))
        #expect(harness.defaults.string(forKey: "bike") == nil)
        await harness.clock.advance(by: .seconds(120))
        #expect(harness.connects == 1)
    }

    @Test func aManualConnectionGetsATimingRowLikeTheOthers() async throws {
        let harness = ManagerHarness(connectsAutomatically: false)
        #expect(harness.connects == 0)
        harness.service.reconnect()
        await harness.clock.advance(by: .milliseconds(800))
        await harness.goLive()
        await harness.clock.advance(by: .seconds(10))
        harness.transport.send(.valueUpdated(bikeID, notifyID, .success([0x56, 0x01])))
        await harness.clock.advance(by: .seconds(2))
        harness.transport.send(.disconnected(bikeID, ignitionOff))
        let timing = try #require(harness.manager.timings.last)
        #expect(timing.kind == .manual)
        #expect(timing.linkedAt != nil)
        #expect(timing.discoveredAt != nil)
        #expect(timing.notifyAt != nil)
        #expect(timing.startSentAt == nil)
        #expect(timing.firstRecordAt != nil)
        #expect(timing.lastRecordAt.map { abs(harness.clock.now.timeIntervalSince($0) - 2) < 0.001 } == true)
        #expect(timing.endedAt == harness.clock.now)
        #expect(timing.requestedAt < (timing.linkedAt ?? .distantPast))
        #expect(timing.endNote?.contains("CBError 6") == true)
        #expect(harness.manager.timings.count == 1)
    }

    @Test func theDefaultGapIsUsedOnAutomaticConnectionsUnlessTheOwnerChangedIt() async throws {
        let harness = ManagerHarness()
        harness.defaults.removeObject(forKey: OpeningSequenceSettings.standard.gapKey)
        harness.linkUp()
        await harness.clock.advance(by: .seconds(5))
        #expect(harness.service.trialSessions.last?.openingSequence?.gap == .milliseconds(500))
        let writes = try #require(harness.service.trialSessions.last?.writes)
        #expect(writes.map(\.bytes) == approvedRecords)
        #expect(abs(writes[1].date.timeIntervalSince(writes[0].date) - 0.5) < 0.001)
        #expect(abs(writes[4].date.timeIntervalSince(writes[3].date) - 0.5) < 0.001)

        harness.transport.send(.disconnected(bikeID, ignitionOff))
        harness.defaults.set(300, forKey: OpeningSequenceSettings.standard.gapKey)
        await harness.clock.advance(by: BikeConnectionManager.minimumReconnectDelay)
        harness.linkUp()
        await harness.clock.advance(by: .seconds(5))
        #expect(harness.service.trialSessions.last?.openingSequence?.gap == .milliseconds(300))
        #expect(harness.defaults.integer(forKey: OpeningSequenceSettings.standard.gapKey) == 300)
    }
}

// R.3: a manual connection with the opening sequence off said "already ran" and went to connected, no data
// 5 s after notify, before the owner had sent START.
@MainActor
@Suite struct ManualConnectionStateTests {
    private func causes(_ harness: ManagerHarness) -> [String] {
        harness.manager.history.map(\.cause)
    }

    @Test func aManualConnectionWithTheSequenceOffWaitsForStartWithoutANoDataState() async {
        let harness = ManagerHarness(connectsAutomatically: false)
        harness.service.reconnect()
        harness.linkUp()
        #expect(harness.service.connectionMode == .manual)
        #expect(harness.manager.state == .startingStream)
        #expect(causes(harness).contains("Notify on 5501 enabled; the opening sequence was not run on this link"))
        #expect(!causes(harness).contains { $0.contains("already ran") })
        await harness.clock.advance(by: .seconds(60))
        #expect(harness.manager.state == .startingStream)
        #expect(!harness.manager.history.contains { $0.state == .connectedNoData })
        #expect(harness.transport.writes.isEmpty)
        harness.transport.send(.valueUpdated(bikeID, notifyID, .success(snapshot)))
        await harness.clock.settle()
        #expect(harness.manager.state == .live)
    }

    @Test func aManualStartLaterStartsTheNoDataTimerThenLiveAtTheFirstRecord() async throws {
        let harness = ManagerHarness(connectsAutomatically: false)
        harness.service.reconnect()
        harness.linkUp()
        await harness.clock.advance(by: .seconds(40))
        try harness.service.write(.start)
        await harness.clock.advance(by: .milliseconds(4_900))
        #expect(harness.manager.state == .startingStream)
        await harness.clock.advance(by: .milliseconds(100))
        #expect(harness.manager.state == .connectedNoData)
        #expect(harness.manager.history.last?.cause == "No data after START")
        harness.transport.send(.valueUpdated(bikeID, notifyID, .success(snapshot)))
        await harness.clock.settle()
        #expect(harness.manager.state == .live)
        #expect(harness.transport.writes.map(\.bytes) == [[0x57, 0x11]])
    }

    @Test func anAutomaticConnectionWithTheSequenceKeepsItsBehaviour() async throws {
        let harness = ManagerHarness()
        harness.linkUp()
        #expect(causes(harness).contains("Notify on 5501 enabled; opening sequence due"))
        await harness.clock.advance(by: .seconds(2))
        #expect(harness.transport.writes.map(\.bytes) == approvedRecords)
        await harness.clock.advance(by: .seconds(5))
        #expect(harness.manager.state == .connectedNoData)
        #expect(harness.manager.history.last?.cause == "No data after the opening sequence")
        harness.transport.send(.valueUpdated(bikeID, notifyID, .success(snapshot)))
        await harness.clock.settle()
        #expect(harness.manager.state == .live)
    }

    @Test func aRestoredLinkWhoseSequenceRanStillTimesFromNotify() {
        #expect(BikeConnectionManager.notifyCause(runsOpeningSequence: false, isManual: false) == "Notify on 5501 enabled; the opening sequence already ran on this link")
        #expect(BikeConnectionManager.notifyCause(runsOpeningSequence: false, isManual: true) == "Notify on 5501 enabled; the opening sequence was not run on this link")
        #expect(BikeConnectionManager.notifyCause(runsOpeningSequence: true, isManual: true) == "Notify on 5501 enabled; opening sequence due")
    }
}
