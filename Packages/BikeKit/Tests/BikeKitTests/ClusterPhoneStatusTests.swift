import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

private let evening = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 21, minute: 5, second: 0))!
private let speedAndRPM: [UInt8] = [0x41, 0x00, 0x00, 0x52, 0x05, 0xDC]
private let sequenceSettings = OpeningSequenceSettings.standard
private let phoneSettings = ClusterPhoneStatusSettings.standard

@MainActor
final class FakePhoneNetwork: PhoneNetworkReading {
    var technology: String?
    private(set) var reads = 0

    init(_ technology: String?) {
        self.technology = technology
    }

    func currentRadioAccessTechnology() -> String? {
        reads += 1
        return technology
    }
}

@MainActor
@Suite struct ResolvedPhoneStatusTests {
    @Test func theDefaultsKeepTodaysBytesAndReadNothing() {
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.lte)
        let defaults = UserDefaults(suiteName: "ResolvedPhoneStatusTests.\(UUID().uuidString)")!
        let resolved = phoneSettings.resolve(in: defaults, network: network)
        #expect(resolved == .standard)
        #expect(resolved.status.bytes == [0x58, 0x00, 0x04, 0x00, 0x00, 0x00])
        #expect(resolved.signalSource == .setting)
        #expect(resolved.networkClassSource == .setting)
        #expect(network.reads == 0)
    }

    @Test func storedSettingsAreReadBack() {
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.nr)
        let defaults = UserDefaults(suiteName: "ResolvedPhoneStatusTests.\(UUID().uuidString)")!
        defaults.set(3, forKey: phoneSettings.signalBarsKey)
        defaults.set(ClusterNetworkTypeSetting.automatic.rawValue, forKey: phoneSettings.networkTypeKey)
        defaults.set(FiveGNetworkPolicy.showNothing.rawValue, forKey: phoneSettings.fiveGPolicyKey)
        let resolved = phoneSettings.resolve(in: defaults, network: network)
        #expect(resolved.status.bytes == [0x58, 0x03, 0x04, 0x00, 0x00, 0x00])
        #expect(resolved.networkClassSource == .automatic)
        #expect(network.reads == 1)
    }

    @Test func unreadableStoredValuesFallBackToOff() {
        let defaults = UserDefaults(suiteName: "ResolvedPhoneStatusTests.\(UUID().uuidString)")!
        defaults.set(9, forKey: phoneSettings.signalBarsKey)
        defaults.set("sometimes", forKey: phoneSettings.networkTypeKey)
        defaults.set("maybe", forKey: phoneSettings.fiveGPolicyKey)
        #expect(phoneSettings.signalBars(in: defaults) == .off)
        #expect(phoneSettings.networkType(in: defaults) == .off)
        #expect(phoneSettings.fiveGPolicy(in: defaults) == .showAsFourG)
    }

    @Test(arguments: ClusterSignalBarsSetting.allCases)
    func aFixedSignalIsSentAsIs(signal: ClusterSignalBarsSetting) {
        var reads = 0
        let resolved = ResolvedPhoneStatus.resolve(signalBars: signal, networkType: .off, fiveGPolicy: .standard) {
            reads += 1
            return PhoneRadioAccessTechnology.lte
        }
        #expect(resolved.status.bytes == [0x58, UInt8(signal.rawValue), 0x04, 0x00, 0x00, 0x00])
        #expect(reads == 0)
    }

    @Test func automaticReadsOnceAndAppliesThe5GPolicy() {
        let cases: [(String?, FiveGNetworkPolicy, UInt8)] = [
            (PhoneRadioAccessTechnology.lte, .showAsFourG, 3),
            (PhoneRadioAccessTechnology.hsdpa, .showAsFourG, 2),
            (PhoneRadioAccessTechnology.edge, .showNothing, 1),
            (PhoneRadioAccessTechnology.nrNSA, .showAsFourG, 3),
            (PhoneRadioAccessTechnology.nr, .showNothing, 0),
            (nil, .showAsFourG, 0),
        ]
        for (technology, policy, expected) in cases {
            var reads = 0
            let resolved = ResolvedPhoneStatus.resolve(signalBars: .four, networkType: .automatic, fiveGPolicy: policy) {
                reads += 1
                return technology
            }
            #expect(resolved.status.bytes == [0x58, 0x04, 0x04, 0x00, 0x00, expected])
            #expect(reads == 1)
        }
    }

    @Test func theLogTextNamesTheValuesAndSourcesButNeverTheTechnology() {
        let resolved = ResolvedPhoneStatus.resolve(signalBars: .two, networkType: .automatic, fiveGPolicy: .showAsFourG) {
            PhoneRadioAccessTechnology.nr
        }
        #expect(resolved.logText == "signal 2, battery 4, class 3 (signal: setting 2; battery: fixed; class: automatic, 5G policy showAsFourG)")
        #expect(ResolvedPhoneStatus.standard.logText == "signal 0, battery 4, class 0 (signal: setting Off; battery: fixed; class: setting Off)")
        #expect(!resolved.logText.contains("CTRadio"))
        #expect(!resolved.logText.contains("NR"))
    }
}

@MainActor
private func makeHarness(_ network: FakePhoneNetwork?, signal: Int? = nil, automatic: Bool = false, policy: FiveGNetworkPolicy? = nil) -> (Harness, FakeClock) {
    let clock = FakeClock(now: evening)
    let harness = Harness(listeningWindow: .seconds(30), phoneStatusGap: .milliseconds(200), clock: clock.bikeClock, phoneNetwork: network)
    harness.defaults.set(true, forKey: sequenceSettings.runsAfterConnectingKey)
    harness.defaults.set(500, forKey: sequenceSettings.gapKey)
    if let signal {
        harness.defaults.set(signal, forKey: phoneSettings.signalBarsKey)
    }
    if automatic {
        harness.defaults.set(ClusterNetworkTypeSetting.automatic.rawValue, forKey: phoneSettings.networkTypeKey)
    }
    if let policy {
        harness.defaults.set(policy.rawValue, forKey: phoneSettings.fiveGPolicyKey)
    }
    return (harness, clock)
}

@MainActor
@Suite struct OpeningSequencePhoneStatusTests {
    @Test func theDefaultsSendTheSameSequenceAsBefore() async {
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.lte)
        let (harness, clock) = makeHarness(network)
        harness.connect()
        await clock.advance(by: .seconds(5))
        let phone = harness.transport.writes.map(\.bytes).filter { $0.first == 0x58 }
        #expect(phone == Array(repeating: [0x58, 0x00, 0x04, 0x00, 0x00, 0x00], count: 3))
        #expect(harness.transport.writes.count == 6)
        #expect(network.reads == 0)
        #expect(harness.service.openSession?.openingSequence?.phoneStatus == .standard)
    }

    @Test func theSettingsGoIntoAllThreeXWritesAndTheNetworkIsReadOnce() async {
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.nr)
        let (harness, clock) = makeHarness(network, signal: 4, automatic: true, policy: .showAsFourG)
        harness.connect()
        await clock.advance(by: .seconds(5))
        let writes = harness.transport.writes.map(\.bytes)
        #expect(writes.count == 6)
        #expect(writes[0].first == 0x56)
        #expect(Array(writes[1...3]) == Array(repeating: [0x58, 0x04, 0x04, 0x00, 0x00, 0x03], count: 3))
        #expect(writes[4] == [0x57, 0x11])
        #expect(writes[5].first == 0x48)
        #expect(network.reads == 1)
        let run = harness.service.openSession?.openingSequence
        #expect(run?.phoneStatus?.status.bytes == [0x58, 0x04, 0x04, 0x00, 0x00, 0x03])
        #expect(run?.phoneStatus?.networkClassSource == .automatic)
        #expect(harness.service.openSession?.networkClassesSent == [.fourG])

        // Nothing is refreshed, resent or read again later in the connection.
        await clock.advance(by: .seconds(120))
        harness.notify(speedAndRPM)
        await clock.advance(by: .seconds(120))
        #expect(harness.transport.writes.count == 6)
        #expect(network.reads == 1)
    }

    @Test func theLogShowsTheResolvedValuesAndNeverTheTechnology() async {
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.lte)
        let (harness, clock) = makeHarness(network, signal: 2, automatic: true)
        harness.connect()
        await clock.advance(by: .seconds(5))
        let entry = await harness.waitForTraffic { $0.note.hasPrefix("Opening sequence phone status:") }
        #expect(entry?.note == "Opening sequence phone status: signal 2, battery 4, class 3 (signal: setting 2; battery: fixed; class: automatic, 5G policy showAsFourG)")
        #expect(entry?.bytes == [0x58, 0x02, 0x04, 0x00, 0x00, 0x03])
        #expect(!harness.traffic.contains { $0.note.contains("CTRadio") || $0.note.contains("LTE") })
    }

    @Test func aNewConnectionReadsAgainOnceForItsOwnSequence() async {
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.lte)
        let (harness, clock) = makeHarness(network, automatic: true)
        harness.connect()
        await clock.advance(by: .seconds(5))
        harness.service.disconnect()
        network.technology = PhoneRadioAccessTechnology.wcdma
        harness.service.reconnect()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        await clock.advance(by: .seconds(5))
        let classes = harness.transport.writes.map(\.bytes).filter { $0.first == 0x58 }.map { $0[5] }
        #expect(classes == [3, 3, 3, 2, 2, 2])
        #expect(network.reads == 2)
    }

    @Test func theButtonPlanFreezesTheValuesShownInItsConfirmation() async throws {
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.lte)
        let (harness, clock) = makeHarness(network, signal: 1, automatic: true)
        harness.defaults.set(false, forKey: sequenceSettings.runsAfterConnectingKey)
        harness.connect()
        let plan = try #require(harness.service.openingSequencePlan())
        #expect(network.reads == 1)
        network.technology = PhoneRadioAccessTechnology.gprs
        harness.service.runOpeningSequence(plan)
        await clock.advance(by: .seconds(5))
        let phone = harness.transport.writes.map(\.bytes).filter { $0.first == 0x58 }
        #expect(phone == Array(repeating: [0x58, 0x01, 0x04, 0x00, 0x00, 0x03], count: 3))
        #expect(network.reads == 1)
    }
}

@MainActor
@Suite struct PhoneStatusTestSendTests {
    private func liveHarness(_ clock: FakeClock, network: FakePhoneNetwork? = nil) async -> Harness {
        let harness = Harness(clock: clock.bikeClock, phoneNetwork: network)
        harness.connect()
        harness.notify(speedAndRPM)
        return harness
    }

    @Test func refusedUntilTheStreamIsLive() async throws {
        let clock = FakeClock(now: evening)
        let harness = Harness(clock: clock.bikeClock)
        let status = try #require(PhoneStatus(signal: 4, networkClass: .none))
        #expect(harness.service.phoneStatusTestRefusal == .notConnected)
        harness.connect()
        #expect(harness.service.phoneStatusTestRefusal == .notLive)
        #expect(throws: BikeWriteError.notLive) { try harness.service.sendPhoneStatusTest(status) }
        #expect(harness.transport.writes.isEmpty)
        let refused = await harness.waitForTraffic { $0.note.hasPrefix("Phone status not sent") }
        #expect(refused?.note == "Phone status not sent (signal 4, battery 4, class 0). \(BikeWriteError.notLive.message)")
        harness.notify(speedAndRPM)
        #expect(harness.service.phoneStatusTestRefusal == nil)
    }

    @Test func oneTapIsExactlyOneXWriteTo5502WithItsLogLine() async throws {
        let clock = FakeClock(now: evening)
        let harness = await liveHarness(clock)
        let status = try #require(PhoneStatus(signal: 4, battery: 4, networkClass: .fourG))
        try harness.service.sendPhoneStatusTest(status)
        #expect(harness.transport.writes.count == 1)
        #expect(harness.transport.writes[0].characteristic == BikeWritePolicy.characteristic)
        #expect(harness.transport.writes[0].bytes == [0x58, 0x04, 0x04, 0x00, 0x00, 0x03])

        let sent = try #require(await harness.waitForTraffic { $0.direction == .sent })
        #expect(sent.note.hasPrefix("Phone status sent: signal 4, battery 4, class 3."))
        #expect(sent.bytes == [0x58, 0x04, 0x04, 0x00, 0x00, 0x03])

        let session = try #require(harness.service.openSession)
        #expect(session.writes.last?.origin == .phoneStatusTest)
        #expect(session.writes.last?.step == .phoneStatus)
        #expect(session.phoneStatusTests.count == 1)
        #expect(session.phoneStatusTests[0].hex == "58 04 04 00 00 03")
        #expect(session.phoneStatusTests[0].accepted)
        #expect(session.phoneStatusTests[0].observation == PhoneStatusObservation())

        await clock.advance(by: .seconds(60))
        #expect(harness.transport.writes.count == 1)
    }

    @Test func tapsAreSpacedByOneAndAHalfSeconds() async throws {
        let clock = FakeClock(now: evening)
        let harness = await liveHarness(clock)
        let first = try #require(PhoneStatus(signal: 4, networkClass: .none))
        let second = try #require(PhoneStatus(signal: 4, networkClass: .twoG))
        try harness.service.sendPhoneStatusTest(first)
        await clock.advance(by: .milliseconds(1_400))
        #expect(harness.service.phoneStatusTestRefusal == .phoneStatusTooSoon)
        #expect(throws: BikeWriteError.phoneStatusTooSoon) { try harness.service.sendPhoneStatusTest(second) }
        #expect(harness.transport.writes.count == 1)
        await clock.advance(by: .milliseconds(100))
        #expect(harness.service.phoneStatusTestRefusal == nil)
        try harness.service.sendPhoneStatusTest(second)
        #expect(harness.transport.writes.map { $0.bytes[5] } == [0, 1])
        #expect(harness.service.openSession?.phoneStatusTests.map(\.id) == [1, 2])
    }

    @Test func aFailedWriteIsRecordedOnceAndNotRetried() async throws {
        let clock = FakeClock(now: evening)
        let harness = await liveHarness(clock)
        harness.transport.isReadyToWrite = false
        let status = try #require(PhoneStatus(signal: 3))
        #expect(throws: BikeWriteError.notReady) { try harness.service.sendPhoneStatusTest(status) }
        await clock.advance(by: .seconds(30))
        #expect(harness.transport.writes.isEmpty)
        let test = try #require(harness.service.openSession?.phoneStatusTests.first)
        #expect(!test.accepted)
        #expect(test.outcome == BikeWriteError.notReady.message)
        let refused = await harness.waitForTraffic { $0.note.hasPrefix("Phone status test: Write X to") }
        #expect(refused?.bytes == [0x58, 0x03, 0x04, 0x00, 0x00, 0x00])
    }

    @Test func refusedWhileTheOpeningSequenceRuns() async throws {
        let clock = FakeClock(now: evening)
        let harness = Harness(clock: clock.bikeClock)
        harness.defaults.set(true, forKey: sequenceSettings.runsAfterConnectingKey)
        harness.connect()
        harness.notify(speedAndRPM)
        #expect(harness.service.isOpeningSequenceActive)
        #expect(harness.service.phoneStatusTestRefusal == .busy)
        await clock.advance(by: .seconds(5))
        #expect(harness.service.phoneStatusTestRefusal == nil)
    }

    @Test func ownerNotesAreKeptPerSend() async throws {
        let clock = FakeClock(now: evening)
        let harness = await liveHarness(clock)
        try harness.service.sendPhoneStatusTest(try #require(PhoneStatus(signal: 4)))
        let session = try #require(harness.service.openSession)
        let notes = PhoneStatusObservation(signalBars: .four, networkType: .none, bluetoothIconSeenAfter: .afterStart)
        harness.service.setPhoneStatusTestObservation(notes, test: 1, inSession: session.id)
        #expect(harness.service.openSession?.phoneStatusTests.first?.observation == notes)
        harness.service.setPhoneStatusTestObservation(PhoneStatusObservation(), test: 9, inSession: session.id)
        #expect(harness.service.openSession?.phoneStatusTests.count == 1)
    }

    @Test func useCurrentPhoneNetworkReadsOnceAndSendsNothing() async {
        let clock = FakeClock(now: evening)
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.nr)
        let harness = await liveHarness(clock, network: network)
        #expect(harness.service.currentPhoneNetworkClass() == .fourG)
        harness.defaults.set(FiveGNetworkPolicy.showNothing.rawValue, forKey: phoneSettings.fiveGPolicyKey)
        #expect(harness.service.currentPhoneNetworkClass() == PhoneNetworkClass.none)
        #expect(network.reads == 2)
        #expect(harness.transport.writes.isEmpty)
    }

    @Test func theOldTenSecondMessageIsNotUsedForPhoneStatus() {
        #expect(BikeWriteError.phoneStatusTooSoon.message == "Refused: wait 1.5 seconds between phone status sends.")
        #expect(PhoneStatusTest.minimumSpacing == .milliseconds(1_500))
    }
}

@MainActor
@Suite struct MockPhoneStatusTests {
    private func collect(_ service: MockBikeService) -> (() -> [BikeTrafficEntry], Task<Void, Never>) {
        var entries: [BikeTrafficEntry] = []
        let stream = service.trafficUpdates()
        let task = Task { @MainActor in
            for await entry in stream {
                entries.append(entry)
            }
        }
        return ({ entries }, task)
    }

    private func settle() async {
        for _ in 0..<50 {
            await Task.yield()
        }
    }

    private func liveTelemetry() -> BikeTelemetry {
        BikeTelemetry(speedKmh: 30, rpm: 3000, gear: .engaged(2))
    }

    @Test func theTestLogsTheSameLineAndWritesNothing() async throws {
        let clock = FakeClock(now: evening)
        let mock = MockBikeService(clock: clock.bikeClock)
        let (entries, task) = collect(mock)
        defer { task.cancel() }
        let status = try #require(PhoneStatus(signal: 2, networkClass: .threeG))
        #expect(mock.phoneStatusTestRefusal == .notConnected)
        #expect(throws: BikeWriteError.notConnected) { try mock.sendPhoneStatusTest(status) }
        mock.override(BikeStatus(connection: .connected, telemetry: liveTelemetry()))
        #expect(mock.phoneStatusTestRefusal == nil)
        try mock.sendPhoneStatusTest(status)
        #expect(mock.phoneStatusTestRefusal == .phoneStatusTooSoon)
        await settle()
        let sent = try #require(entries().first { $0.direction == .sent })
        #expect(sent.note == "Phone status sent: signal 2, battery 4, class 2, to the mock bike only. Nothing reached a real bike.")
        #expect(sent.bytes == [0x58, 0x02, 0x04, 0x00, 0x00, 0x02])
        #expect(sent.origin == .mock)
    }

    @Test func aMockConnectionLogsTheSettingsOnce() async {
        let suite = "MockPhoneStatusTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(4, forKey: phoneSettings.signalBarsKey)
        defaults.set(ClusterNetworkTypeSetting.automatic.rawValue, forKey: phoneSettings.networkTypeKey)
        let network = FakePhoneNetwork(PhoneRadioAccessTechnology.lte)
        let configured = MockBikeService(defaults: defaults, phoneNetwork: network)
        configured.override(.disconnected)
        let (entries, task) = collect(configured)
        defer { task.cancel() }
        configured.override(BikeStatus(connection: .connected, telemetry: liveTelemetry()))
        configured.override(BikeStatus(connection: .connected, telemetry: nil))
        await settle()
        let notes = entries().filter { $0.note.hasPrefix("Opening sequence phone status:") }
        #expect(notes.count == 1)
        #expect(notes.first?.bytes == [0x58, 0x04, 0x04, 0x00, 0x00, 0x03])
        #expect(notes.first?.note.hasSuffix("Mock bike: nothing was sent.") == true)
        #expect(network.reads == 1)
    }
}
