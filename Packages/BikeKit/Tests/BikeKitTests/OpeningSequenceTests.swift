import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

// Virtual time: sleeps wait until the test advances the clock past their deadline. Nothing really sleeps.
@MainActor
final class FakeClock {
    private struct Sleeper {
        let id: Int
        let deadline: Date
        let continuation: CheckedContinuation<Void, any Error>
    }

    private(set) var now: Date
    private(set) var requested: [Duration] = []
    private var sleepers: [Sleeper] = []
    private var nextID = 0

    init(now: Date) {
        self.now = now
    }

    var bikeClock: BikeClock {
        BikeClock(now: { self.now }, sleep: { duration in try await self.sleep(duration) })
    }

    func sleep(_ duration: Duration) async throws {
        requested.append(duration)
        let id = nextID
        nextID += 1
        let deadline = now.addingTimeInterval(duration.timeInterval)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                MainActor.assumeIsolated {
                    if Task.isCancelled {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    func advance(by duration: Duration) async {
        await settle()
        let target = now.addingTimeInterval(duration.timeInterval)
        let due = target.addingTimeInterval(0.000_001)
        while let next = sleepers.filter({ $0.deadline <= due }).min(by: { ($0.deadline, $0.id) < ($1.deadline, $1.id) }) {
            sleepers.removeAll { $0.id == next.id }
            now = max(now, next.deadline)
            next.continuation.resume()
            await settle()
        }
        now = target
        await settle()
    }

    func settle() async {
        for _ in 0..<50 {
            await Task.yield()
        }
    }

    private func cancel(_ id: Int) {
        guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return }
        sleepers.remove(at: index).continuation.resume(throwing: CancellationError())
    }
}

private let settings = OpeningSequenceSettings.standard
private let start = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 19, minute: 37, second: 10))!
private let approved: [[UInt8]] = [
    [0x56, 0x4B, 0x65, 0x73, 0x74, 0x72, 0x65, 0x6C, 0x24],
    [0x58, 0x00, 0x04, 0x00, 0x00, 0x00],
    [0x58, 0x00, 0x04, 0x00, 0x00, 0x00],
    [0x58, 0x00, 0x04, 0x00, 0x00, 0x00],
    [0x57, 0x11],
    [0x48, 0x07, 0x25, 0x01],
]

// The timing tests pin the gap they were written for; the default has its own test.
@MainActor
private func makeHarness(runsAfterConnecting: Bool = true, gap: Int? = 250) -> (Harness, FakeClock) {
    let clock = FakeClock(now: start)
    let harness = Harness(listeningWindow: .seconds(30), phoneStatusGap: .milliseconds(200), clock: clock.bikeClock)
    harness.defaults.set(runsAfterConnecting, forKey: settings.runsAfterConnectingKey)
    if let gap {
        harness.defaults.set(gap, forKey: settings.gapKey)
    }
    return (harness, clock)
}

@MainActor
private func reconnect(_ harness: Harness) {
    harness.service.reconnect()
    harness.transport.send(.connected(bikeID))
    harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
    harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
}

@MainActor
@Suite struct OpeningSequenceTests {
    @Test func sendsExactlyTheApprovedBytesInOrderTo5502() async {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.map(\.bytes) == approved)
        #expect(harness.transport.writes.allSatisfy { $0.characteristic == BikeWritePolicy.characteristic })
        #expect(!harness.transport.writes.contains { $0.bytes.first == 0x4D || $0.bytes == N112Builders.keepAlive || $0.bytes == [0x57, 0xFF] })
        #expect(!harness.transport.writes.contains { $0.bytes.first == 0x58 && $0.bytes.last != 0 })
        #expect(harness.service.openingSequenceProgress == .finished)
        let session = harness.service.openSession
        #expect(session?.writes.allSatisfy { $0.origin == .openingSequence && $0.accepted } == true)
        #expect(session?.networkClassesSent == [PhoneNetworkClass.none])
        #expect(session?.openingSequence?.trigger == .automatic)
        #expect(session?.runsOpeningSequenceAfterConnecting == true)
        #expect(OpeningSequence.steps == [.deviceName, .phoneStatus, .start, .time])
        harness.service.disconnect()
    }

    @Test(arguments: [250, 100, 1000, 400])
    func waitsHalfASecondThenSpacesRecordsByTheGapAndXBy200Milliseconds(gap: Int) async throws {
        let (harness, clock) = makeHarness(gap: gap)
        harness.connect()
        let notifiedAt = try #require(harness.service.openSession?.startedAt)
        await clock.advance(by: .seconds(5))
        let dates = harness.service.openSession?.writes.map(\.date) ?? []
        try #require(dates.count == 6)
        let offsets = zip(dates, [notifiedAt] + dates).map { Int(($0.timeIntervalSince($1) * 1000).rounded()) }
        #expect(offsets == [500, gap, 200, 200, gap, gap])
        #expect(harness.service.openSession?.openingSequence?.gap == .milliseconds(gap))
        harness.service.disconnect()
    }

    @Test func firstWriteWaitsHalfASecondAfterNotify() async {
        let (harness, clock) = makeHarness()
        harness.connect()
        #expect(harness.service.openingSequenceProgress == .waiting)
        await clock.advance(by: .milliseconds(499))
        #expect(harness.transport.writes.isEmpty)
        #expect(harness.service.openingSequenceProgress == .waiting)
        #expect(!harness.service.canSend(.deviceName))
        await clock.advance(by: .milliseconds(1))
        #expect(harness.transport.writes.map(\.bytes) == [approved[0]])
        #expect(harness.service.openingSequenceProgress == .sending(.deviceName, repeat: 1))
        await clock.advance(by: .milliseconds(250))
        #expect(harness.service.openingSequenceProgress == .sending(.phoneStatus, repeat: 1))
        #expect(harness.service.openingSequenceProgress.text == "Sending X 1 of 3")
        harness.service.disconnect()
    }

    @Test func timeRecordComesFromTheInjectedClockInTheBuildersFormat() async throws {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .seconds(5))
        let time = try #require(harness.transport.writes.last?.bytes)
        let expected = try #require(BikeClockTime(start, calendar: .current)?.bytes)
        #expect(time == expected)
        #expect(time == N112Builders.time(hour: 19, minute: 37))
        harness.service.disconnect()
    }

    @Test func aRefusedWriteStopsTheSequenceWithNothingAfterIt() async {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .milliseconds(500))
        harness.transport.isReadyToWrite = false
        await clock.advance(by: .seconds(10))
        #expect(harness.transport.writes.map(\.bytes) == [approved[0]])
        guard case .stopped(let reason) = harness.service.openingSequenceProgress else {
            Issue.record("The sequence did not stop")
            return
        }
        #expect(reason.hasPrefix("X 1 of 3 not sent"))
        #expect(harness.service.openSession?.haltReason != nil)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Opening sequence stopped: X 1 of 3 not sent") } != nil)
        harness.transport.isReadyToWrite = true
        await clock.advance(by: .seconds(10))
        #expect(harness.transport.writes.count == 1)
        harness.service.disconnect()
    }

    @Test func aFailedTransportWriteStopsTheSequence() async {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .milliseconds(1150))
        #expect(harness.transport.writes.count == 4)
        harness.transport.writeError = .notReady
        await clock.advance(by: .seconds(10))
        #expect(harness.transport.writes.count == 4)
        #expect(harness.service.openSession?.writes.last?.accepted == false)
        #expect(harness.service.openSession?.writes.last?.step == .start)
        #expect(harness.service.openingSequenceProgress.text.hasPrefix("Stopped: START not sent"))
        harness.service.disconnect()
    }

    @Test func aLinkDropStopsItWithNoResendAndAFreshConnectionRunsItAgain() async {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .milliseconds(950))
        #expect(harness.transport.writes.count == 3)
        harness.transport.send(.disconnected(bikeID, BikeTransportError(message: "timed out", isConnectionTimeout: true)))
        await clock.advance(by: .seconds(10))
        #expect(harness.transport.writes.count == 3)
        let first = harness.service.trialSessions.first
        #expect(first?.openingSequence?.progress == .stopped("Disconnected by the bike: CBError 6, timed out (the bike went silent or ignition was turned off)"))
        #expect(harness.service.lastDisconnectCause == .linkLost(BikeTransportError(message: "timed out", isConnectionTimeout: true)))

        reconnect(harness)
        await clock.advance(by: .seconds(5))
        #expect(harness.service.trialSessions.count == 2)
        #expect(Array(harness.transport.writes.map(\.bytes).dropFirst(3)) == approved)
        #expect(harness.service.openingSequenceProgress == .finished)
        harness.service.disconnect()
    }

    @Test func runsOncePerConnection() async throws {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .milliseconds(100))
        #expect(!harness.service.canRunOpeningSequence)
        harness.service.startOpeningSequence(.button, plan: nil)
        #expect(await harness.waitForTraffic { $0.note == "Opening sequence not started: it is already running in this connection. Nothing was sent." } != nil)
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.count == 6)
        #expect(harness.service.openingSequencePlan() == nil)
        harness.service.startOpeningSequence(.button, plan: nil)
        #expect(await harness.waitForTraffic { $0.note == "Opening sequence not started: it already ran in this connection. Nothing was sent." } != nil)
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.count == 6)

        harness.service.disconnect()
        reconnect(harness)
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.count == 12)
        harness.service.disconnect()
    }

    @Test func aStoppedSequenceIsRefusedUntilReconnecting() async {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .milliseconds(500))
        harness.transport.isReadyToWrite = false
        await clock.advance(by: .seconds(1))
        harness.transport.isReadyToWrite = true
        #expect(!harness.service.canRunOpeningSequence)
        harness.service.startOpeningSequence(.button, plan: nil)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Opening sequence not started: it stopped earlier in this connection") } != nil)
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.count == 1)
        harness.service.disconnect()
    }

    enum Cancel: CaseIterable {
        case disconnect
        case stop
        case sourceSwitch
    }

    @Test(arguments: Cancel.allCases)
    func disconnectStopAndSourceSwitchCancelIt(_ cancel: Cancel) async {
        let (harness, clock) = makeHarness()
        let selector = BikeServiceSelector(mock: MockBikeService(), real: harness.service, source: .real)
        selector.start()
        harness.connect()
        await clock.advance(by: .milliseconds(750))
        #expect(harness.transport.writes.count == 2)
        switch cancel {
        case .disconnect: harness.service.disconnect()
        case .stop: harness.service.stopWriteTrial()
        case .sourceSwitch: selector.select(.mock)
        }
        await clock.advance(by: .seconds(10))
        #expect(harness.transport.writes.count == 2)
        let expected: BikeDisconnectCause = switch cancel {
        case .disconnect: .disconnectButton
        case .stop: .writeTrialStop
        case .sourceSwitch: .sourceSwitched(to: .mock)
        }
        #expect(harness.service.lastDisconnectCause == expected)
        #expect(harness.service.openingSequenceProgress == .stopped(expected.note))
        #expect(await harness.waitForTraffic { $0.note == "Opening sequence stopped: \(expected.note). Nothing further was sent." } != nil)
        selector.stop()
    }

    @Test func neverStartsWithTheToggleOff() async {
        let (harness, clock) = makeHarness(runsAfterConnecting: false)
        harness.connect()
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.isEmpty)
        #expect(harness.service.openingSequenceProgress == .notRun)
        #expect(harness.service.openSession?.runsOpeningSequenceAfterConnecting == false)
        #expect(harness.service.canRunOpeningSequence)
        harness.service.disconnect()
    }

    @Test func neverStartsOnTheMockSource() async {
        let (harness, clock) = makeHarness()
        harness.service.stop()
        let selector = BikeServiceSelector(mock: MockBikeService(), real: harness.service, source: .mock)
        selector.start()
        harness.service.scan()
        #expect(!harness.service.isScanning)
        harness.service.startOpeningSequence(.button, plan: nil)
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.isEmpty)
        #expect(!harness.service.canRunOpeningSequence)
        #expect(harness.service.openingSequencePlan() == nil)
        #expect(harness.service.openingSequenceProgress == .notRun)
        #expect(await harness.waitForTraffic { $0.note == "Opening sequence not started: the real bike source is not selected. Nothing was sent." } != nil)
        selector.stop()
    }

    @Test func neverStartsWithoutNotifyConfirmed() async {
        let (harness, clock) = makeHarness()
        harness.connectToNotify()
        #expect(harness.service.phase == .enablingNotifications)
        harness.service.startOpeningSequence(.button, plan: nil)
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.isEmpty)
        #expect(harness.service.openingSequencePlan() == nil)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Opening sequence not started: the bike is not connected with notify on 5501 confirmed") } != nil)
        harness.service.disconnect()
    }

    @Test func theButtonSendsTheFrozenPlanItShowed() async throws {
        let (harness, clock) = makeHarness(runsAfterConnecting: false, gap: nil)
        harness.connect()
        await clock.advance(by: .seconds(2))
        let plan = try #require(harness.service.openingSequencePlan())
        #expect(plan.records.map(\.bytes) == approved)
        #expect(plan.gap == .milliseconds(OpeningSequence.defaultGapMilliseconds))
        harness.service.runOpeningSequence(plan)
        await clock.settle()
        #expect(harness.transport.writes.count == 1)
        await clock.advance(by: .seconds(120))
        #expect(harness.transport.writes.map(\.bytes) == approved)
        #expect(harness.service.openSession?.openingSequence?.trigger == .button)
        harness.service.disconnect()
    }

    @Test func gapSettingClampsTo100Through1000Milliseconds() throws {
        #expect(OpeningSequence.clampedGap(milliseconds: 0) == 100)
        #expect(OpeningSequence.clampedGap(milliseconds: 99) == 100)
        #expect(OpeningSequence.clampedGap(milliseconds: 250) == 250)
        #expect(OpeningSequence.clampedGap(milliseconds: 1001) == 1000)
        #expect(OpeningSequence.defaultGapMilliseconds == 500)
        #expect(OpeningSequence.delayAfterNotify == .milliseconds(500))
        let defaults = try #require(UserDefaults(suiteName: "OpeningSequenceTests.\(UUID().uuidString)"))
        #expect(settings.gapMilliseconds(in: defaults) == 500)
        defaults.set(20, forKey: settings.gapKey)
        #expect(settings.gapMilliseconds(in: defaults) == 100)
        defaults.set(5000, forKey: settings.gapKey)
        #expect(settings.gapMilliseconds(in: defaults) == 1000)
        #expect(OpeningSequencePlan(gapMilliseconds: 10, at: start)?.gap == .milliseconds(100))
        #expect(OpeningSequencePlan(gapMilliseconds: 9000, at: start)?.gap == .milliseconds(1000))
    }

    @Test func progressReadsAsPlainText() {
        let texts = [
            OpeningSequenceProgress.notRun,
            .waiting,
            .sending(.deviceName, repeat: 1),
            .sending(.phoneStatus, repeat: 1),
            .sending(.phoneStatus, repeat: 2),
            .sending(.phoneStatus, repeat: 3),
            .sending(.start, repeat: 1),
            .sending(.time, repeat: 1),
            .finished,
            .stopped("Disconnected by you: Stop."),
        ].map(\.text)
        #expect(texts == [
            "Not run", "Waiting", "Sending V", "Sending X 1 of 3", "Sending X 2 of 3", "Sending X 3 of 3",
            "Sending START", "Sending H", "Finished", "Stopped: Disconnected by you: Stop",
        ])
    }

    @Test func writesAreLoggedAndTaggedAsTheSequence() async {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .seconds(5))
        let sent = harness.traffic.filter { $0.direction == .sent }
        #expect(sent.count == 6)
        #expect(sent.allSatisfy { $0.note.hasPrefix("Opening sequence: Write ") && $0.note.contains("to 5502, without response") })
        #expect(sent.map(\.bytes) == approved)
        harness.service.disconnect()
    }
}

@MainActor
@Suite struct OpeningSequenceAndWriteTrialTests {
    @Test func manualStepsAreUnavailableWhileItRunsAndCountAfterwards() async {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .milliseconds(600))
        for step in BikeWriteStep.allCases {
            #expect(!harness.service.canSend(step, networkClass: .zero))
            #expect(harness.service.plan(step, networkClass: .zero) == nil)
        }
        await clock.advance(by: .seconds(5))
        let session = harness.service.openSession
        #expect(session?.stepsSent == Set(OpeningSequence.steps))
        #expect(session?.manualStepsSent.isEmpty == true)
        for step in OpeningSequence.steps {
            #expect(!harness.service.canSend(step, networkClass: .zero))
        }
        #expect(harness.service.canSend(.riderName))
        #expect(harness.transport.writes.count == 6)
        harness.service.disconnect()
    }

    @Test func refusedWhileAManualStepsWindowIsOpenOrAfterManualSteps() async throws {
        let (harness, clock) = makeHarness(runsAfterConnecting: false)
        harness.connect()
        harness.service.send(try #require(harness.service.plan(.deviceName, networkClass: .zero)))
        for _ in 0..<300 where harness.service.activeWindow == nil {
            await Task.yield()
        }
        #expect(harness.service.activeWindow != nil)
        harness.service.startOpeningSequence(.button, plan: nil)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Opening sequence not started: a write-trial listening window is open") } != nil)
        harness.service.closeListeningWindow(early: true)
        harness.service.trialTask?.cancel()
        #expect(!harness.service.canRunOpeningSequence)
        harness.service.startOpeningSequence(.button, plan: nil)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Opening sequence not started: write-trial steps were already sent") } != nil)
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.count == 1)
        harness.service.disconnect()
    }

    @Test func refusedWhileAManualStepIsInFlight() async throws {
        let (harness, clock) = makeHarness(runsAfterConnecting: false)
        harness.connect()
        harness.service.sendingStep = .deviceName
        harness.service.startOpeningSequence(.button, plan: nil)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Opening sequence not started: a write-trial step is being sent") } != nil)
        await clock.advance(by: .seconds(5))
        #expect(harness.transport.writes.isEmpty)
        harness.service.disconnect()
    }
}

@MainActor
@Suite struct StreamHealthTests {
    @Test func computesTimeToFirstRecordRateAndStall() {
        var health = BikeStreamHealth(startSentAt: start)
        #expect(health.secondsToFirstRecord == nil)
        #expect(health.recordsPerSecond(at: start) == 0)
        #expect(!health.isSilentTooLong(at: start.addingTimeInterval(2.9)))
        #expect(health.isSilentTooLong(at: start.addingTimeInterval(3)))

        _ = health.record(7, at: start.addingTimeInterval(0.097))
        #expect(health.secondsToFirstRecord.map { abs($0 - 0.097) < 0.0001 } == true)
        for tick in 1...60 {
            _ = health.record(1, at: start.addingTimeInterval(0.097 + Double(tick) * 0.075))
        }
        let at = start.addingTimeInterval(4.6)
        #expect(abs(health.recordsPerSecond(at: at) - 67.0 / 4.6) < 0.0001)
        let later = start.addingTimeInterval(9)
        _ = health.record(2, at: later)
        #expect(abs(health.recordsPerSecond(at: later) - 10.0 / 5.0) < 0.0001)
        #expect(health.recordCount == 69)

        #expect(health.noticeStall(at: later.addingTimeInterval(2.9)) == nil)
        let stall = health.noticeStall(at: later.addingTimeInterval(3))
        #expect(stall?.silentSince == later)
        #expect(health.isStalled)
        #expect(health.noticeStall(at: later.addingTimeInterval(4)) == nil)
        let ended = health.record(1, at: later.addingTimeInterval(5))
        #expect(ended?.endedAt == later.addingTimeInterval(5))
        #expect(!health.isStalled)
        #expect(health.stalls.count == 1)
    }

    @Test func readoutFollowsTheStreamAfterStartAndOnlyNotices() async throws {
        let (harness, clock) = makeHarness()
        harness.connect()
        await clock.advance(by: .milliseconds(1150))
        #expect(harness.service.streamHealth == nil)
        await clock.advance(by: .milliseconds(250))
        let startSentAt = try #require(harness.service.streamHealth?.startSentAt)
        #expect(harness.service.openSession?.writes.first { $0.step == .start }?.date == startSentAt)

        await clock.advance(by: .milliseconds(97))
        harness.notify([0x54, 0x00, 0x4F, 0x01, 0x2D, 0xC8, 0x00])
        #expect(harness.service.streamHealth?.secondsToFirstRecord.map { abs($0 - 0.097) < 0.0001 } == true)
        #expect(await harness.waitForTraffic { $0.note == "Stream health: first record 97 ms after START" } != nil)
        for _ in 0..<50 {
            await clock.advance(by: .milliseconds(75))
            harness.notify([0x56, 0x02])
        }
        #expect(harness.service.streamHealth?.recordCount == 52)
        #expect(harness.service.streamHealth?.isStalled == false)
        #expect(harness.service.streamHealth?.rateSamples.isEmpty == true)

        await clock.advance(by: .seconds(4))
        #expect(harness.service.streamHealth?.rateSamples.count == 1)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Stream health: ") && $0.note.hasSuffix("records per second over the last 5 s") } != nil)
        #expect(harness.service.streamHealth?.isStalled == true)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Stream stall: no record for 3.") } != nil)
        let writesBefore = harness.transport.writes.count
        let commandsBefore = harness.transport.commands.count
        await clock.advance(by: .seconds(10))
        #expect(harness.transport.writes.count == writesBefore)
        #expect(harness.transport.commands.count == commandsBefore)
        #expect(harness.service.phase == .connected)
        #expect(harness.service.streamHealth?.stalls.count == 1)

        harness.notify([0x56, 0x02])
        #expect(harness.service.streamHealth?.isStalled == false)
        #expect(await harness.waitForTraffic { $0.note.hasPrefix("Stream resumed after") } != nil)
        harness.service.disconnect()
        let before = harness.service.trialSessions.last?.streamHealth?.stalls.count
        await clock.advance(by: .seconds(10))
        #expect(harness.service.trialSessions.last?.streamHealth?.stalls.count == before)
    }

    @Test func aManualStartAlsoStartsTheReadout() async throws {
        let (harness, _) = makeHarness(runsAfterConnecting: false)
        harness.connect()
        try harness.service.write(.start)
        #expect(harness.service.streamHealth != nil)
        #expect(harness.service.openSession?.writes.first?.origin == .writeTrial)
        harness.service.disconnect()
    }
}
