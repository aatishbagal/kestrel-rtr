import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

private let evening = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 19, minute: 54, second: 0))!
private let speedAndRPM: [UInt8] = [0x41, 0x00, 0x00, 0x52, 0x05, 0xDC]

private func record(_ bytes: [UInt8]) -> N112ParseEvent {
    var parser = N112StreamParser()
    return parser.consume(bytes)[0]
}

@Suite struct RidingModeAccumulatorTests {
    @Test func theModeFollowsEveryHeartbeatChangeWithinAConnection() throws {
        var accumulator = N112TelemetryAccumulator()
        accumulator.apply(record(speedAndRPM), at: evening)
        accumulator.apply(record([0x52, 0x05, 0xDC]), at: evening)
        #expect(accumulator.telemetry?.ridingMode == nil)
        let sequence: [(UInt8, RidingMode)] = [(0x02, .sport), (0x03, .rain), (0x01, .urban), (0x02, .sport)]
        for (index, (raw, mode)) in sequence.enumerated() {
            let changeAt = evening.addingTimeInterval(Double(index) * 3)
            accumulator.apply(record([0x56, raw]), at: changeAt)
            accumulator.apply(record([0x56, raw]), at: changeAt.addingTimeInterval(1))
            let telemetry = try #require(accumulator.telemetry)
            #expect(telemetry.ridingMode == mode)
            #expect(telemetry.ridingModeChangedAt == changeAt)
        }
    }

    @Test func otherRecordsLeaveTheModeAlone() throws {
        var accumulator = N112TelemetryAccumulator()
        accumulator.apply(record(speedAndRPM), at: evening)
        accumulator.apply(record([0x52, 0x06, 0xD6]), at: evening)
        accumulator.apply(record([0x56, 0x01]), at: evening)
        let others: [[UInt8]] = [[0x50, 0x02], [0x45, 0x02], [0x46, 0x07], [0x57, 0xF0], [0x52, 0x06, 0xD6], [0x41, 0x10, 0x00]]
        for (offset, bytes) in others.enumerated() {
            accumulator.apply(record(bytes), at: evening.addingTimeInterval(Double(offset + 1)))
        }
        let telemetry = try #require(accumulator.telemetry)
        #expect(telemetry.ridingMode == .urban)
        #expect(telemetry.ridingModeChangedAt == evening)
    }

    @Test func anUnknownValueStaysUnknownAndIsNotNamed() throws {
        var accumulator = N112TelemetryAccumulator()
        accumulator.apply(record(speedAndRPM), at: evening)
        accumulator.apply(record([0x52, 0x05, 0xDC]), at: evening)
        accumulator.apply(record([0x56, 0x00]), at: evening)
        let telemetry = try #require(accumulator.telemetry)
        #expect(telemetry.ridingMode == .unknown(0x00))
        #expect(telemetry.ridingMode?.title == nil)
    }
}

@Suite struct FuelResendTests {
    // R.3: 46 08 at START, 46 07 when the bike was upright, then 46 08 again. Every resend is applied.
    @Test func eightSevenEightIsFollowedWithEachReadTime() throws {
        var accumulator = N112TelemetryAccumulator()
        accumulator.apply(record(speedAndRPM), at: evening)
        accumulator.apply(record([0x52, 0x05, 0xDC]), at: evening)
        let readings: [(UInt8, TimeInterval)] = [(0x08, 0.149), (0x07, 76.491), (0x08, 107.656)]
        for (raw, seconds) in readings {
            let at = evening.addingTimeInterval(seconds)
            accumulator.apply(record([0x46, raw]), at: at)
            let telemetry = try #require(accumulator.telemetry)
            #expect(telemetry.fuelBars == Int(raw))
            #expect(telemetry.fuelReadAt == at)
        }
    }

    @Test func aResendOfTheSameValueStillUpdatesTheReadTime() throws {
        var accumulator = N112TelemetryAccumulator()
        accumulator.apply(record(speedAndRPM), at: evening)
        accumulator.apply(record([0x52, 0x05, 0xDC]), at: evening)
        accumulator.apply(record([0x46, 0x08]), at: evening)
        accumulator.apply(record([0x46, 0x08]), at: evening.addingTimeInterval(30))
        #expect(accumulator.telemetry?.fuelReadAt == evening.addingTimeInterval(30))
    }
}

@MainActor
@Suite struct RidingModeServiceTests {
    @Test func aFirstUnknownModeIsLoggedOnceAndChangesNameBothSides() async {
        let harness = Harness()
        harness.connect()
        harness.notify(speedAndRPM + [0x56, 0x09, 0x56, 0x09])
        harness.notify([0x56, 0x02])
        harness.notify([0x56, 0x07])
        _ = await harness.waitForTraffic { $0.note.hasPrefix("Heartbeat 02 to 07") }
        let notes = harness.traffic.map(\.note).filter { $0.hasPrefix("Heartbeat") }
        #expect(notes == [
            "Heartbeat 09: riding mode unknown, shown as no mode",
            "Heartbeat 09 to 02 (riding mode unknown to Sport)",
            "Heartbeat 02 to 07 (riding mode Sport to unknown)",
        ])
        #expect(harness.service.status.telemetry?.ridingMode == .unknown(0x07))
        #expect(harness.service.fields[.heartbeat]?.value == "Riding mode unknown (raw 07)")
        #expect(!harness.traffic.contains { $0.note == "Raw record 56" })
    }

    @Test func theSimulatedRideChangesModeWithinOneConnection() {
        var changesWithinAConnection = 0
        var modesSeen: Set<RidingMode> = []
        for seed in UInt64(1)...6 {
            var simulator = MockRideSimulator(seed: seed)
            var lastMode: RidingMode?
            for tick in 0..<2_400 {
                simulator.advance(by: 0.25, at: evening.addingTimeInterval(Double(tick) * 0.25))
                guard simulator.status.connection == .connected else {
                    lastMode = nil
                    continue
                }
                guard let mode = simulator.status.telemetry?.ridingMode else { continue }
                modesSeen.insert(mode)
                if let lastMode, lastMode != mode {
                    changesWithinAConnection += 1
                }
                lastMode = mode
            }
        }
        #expect(changesWithinAConnection > 0)
        #expect(modesSeen.isSubset(of: [.urban, .sport, .rain]))
        #expect(modesSeen.count > 1)
    }
}

@MainActor
@Suite struct TrafficBufferTests {
    @Test func theBufferCoversAMinuteOfLagAtTheObservedRate() {
        #expect(TrafficBroadcaster.bufferLimit >= 24 * 60)
    }

    @Test func droppedEntriesAreCountedAndLoggedWhenThereIsRoom() async throws {
        let broadcaster = TrafficBroadcaster()
        let stream = broadcaster.updates()
        let overflow = 5
        for index in 0..<(TrafficBroadcaster.bufferLimit + overflow) {
            broadcaster.send(BikeTrafficEntry(direction: .event, note: "Entry \(index)", origin: .realBike))
        }
        var iterator = stream.makeAsyncIterator()
        let first = try #require(await iterator.next())
        #expect(first.note == "Entry \(overflow)")
        // A send into a full buffer keeps the count; once the consumer has caught up a little, the next send
        // is followed by the notice.
        for _ in 0..<9 {
            _ = await iterator.next()
        }
        broadcaster.send(BikeTrafficEntry(direction: .event, note: "After the lag", origin: .realBike))
        let waiting = TrafficBroadcaster.bufferLimit - 10 + 2
        var notes: [String] = []
        for _ in 0..<waiting {
            guard let entry = await iterator.next() else { break }
            notes.append(entry.note)
        }
        #expect(notes.count == waiting)
        #expect(notes.suffix(2) == ["After the lag", "Log fell behind: 5 earlier entries were dropped before reaching the log. Session bytes are unaffected."])
        #expect(notes.filter { $0.hasPrefix("Log fell behind") }.count == 1)
    }

    @Test func nothingIsDroppedOrAnnouncedWithinTheBuffer() async {
        let broadcaster = TrafficBroadcaster()
        let stream = broadcaster.updates()
        for index in 0..<1_440 {
            broadcaster.send(BikeTrafficEntry(direction: .event, note: "Entry \(index)", origin: .realBike))
        }
        var iterator = stream.makeAsyncIterator()
        var received = 0
        while received < 1_440, let entry = await iterator.next() {
            #expect(entry.note == "Entry \(received)")
            received += 1
        }
        #expect(received == 1_440)
    }
}

@MainActor
@Suite struct RiderNameSendTests {
    private func riderName() throws -> RiderName {
        try RiderName(validating: "Rider")
    }

    private func liveHarness(_ clock: FakeClock) -> Harness {
        let harness = Harness(clock: clock.bikeClock)
        harness.connect()
        harness.notify(speedAndRPM + [0x56, 0x02])
        return harness
    }

    @Test func refusedUntilTheStreamIsLive() async throws {
        let name = try riderName()
        let clock = FakeClock(now: evening)
        let harness = Harness(clock: clock.bikeClock)
        #expect(harness.service.riderNameRefusal == .notConnected)
        harness.connect()
        #expect(harness.service.riderNameRefusal == .notLive)
        #expect(throws: BikeWriteError.notLive) { try harness.service.sendRiderName(name) }
        #expect(harness.transport.writes.isEmpty)
        let refused = await harness.waitForTraffic { $0.note.hasPrefix("M record (rider name, 5 characters) not sent") }
        #expect(refused?.bytes == nil)
        harness.notify(speedAndRPM)
        #expect(harness.service.riderNameRefusal == nil)
    }

    @Test func oneConfirmedSendIsExactlyOneMaskedMWriteTo5502() async throws {
        let name = try riderName()
        let clock = FakeClock(now: evening)
        let harness = liveHarness(clock)
        try harness.service.sendRiderName(name)
        #expect(harness.transport.writes.count == 1)
        #expect(harness.transport.writes[0].characteristic == BikeWritePolicy.characteristic)
        #expect(harness.transport.writes[0].bytes == [0x4D, 0x52, 0x69, 0x64, 0x65, 0x72, 0x24])

        let sent = try #require(await harness.waitForTraffic { $0.direction == .sent })
        #expect(sent.note.hasPrefix("M record sent (rider name, 5 characters)"))
        #expect(sent.bytes == [0x4D, 0, 0, 0, 0, 0, 0x24])
        #expect(sent.maskedOffsets == Set(1...5))
        #expect(BikeIdentifierMask.hex(sent.bytes ?? [], masking: sent.maskedOffsets) == "4D XX XX XX XX XX 24")

        let write = try #require(harness.service.openSession?.writes.last)
        #expect(write.origin == .riderNameSetting)
        #expect(write.step == .riderName)
        #expect(write.maskedHex == "4D XX XX XX XX XX 24")
        #expect(!write.bytes.contains(0x52))
        #expect(harness.service.openSession?.riderNameObservation == RiderNameObservation())
        #expect(harness.service.openSession?.manualStepsSent.isEmpty == true)
    }

    @Test func aSecondSendWaitsTenSecondsAndNothingIsRetried() async throws {
        let name = try riderName()
        let clock = FakeClock(now: evening)
        let harness = liveHarness(clock)
        try harness.service.sendRiderName(name)
        await clock.advance(by: .milliseconds(9_900))
        #expect(harness.service.riderNameRefusal == .tooSoon)
        #expect(throws: BikeWriteError.tooSoon) { try harness.service.sendRiderName(name) }
        await clock.advance(by: .seconds(60))
        #expect(harness.transport.writes.count == 1)
        #expect(harness.service.riderNameRefusal == nil)
        try harness.service.sendRiderName(name)
        #expect(harness.transport.writes.count == 2)
    }

    @Test func aFailedWriteIsReportedOnceAndNotRetried() async throws {
        let name = try riderName()
        let clock = FakeClock(now: evening)
        let harness = liveHarness(clock)
        harness.transport.isReadyToWrite = false
        #expect(throws: BikeWriteError.notReady) { try harness.service.sendRiderName(name) }
        await clock.advance(by: .seconds(30))
        #expect(harness.transport.writes.isEmpty)
        let refused = await harness.waitForTraffic { $0.note.contains("not sent") }
        #expect(refused?.note.hasPrefix("Write M record (rider name, 5 characters) to") == true)
        #expect(refused?.bytes == [0x4D, 0, 0, 0, 0, 0, 0x24])
    }

    @Test func refusedWhileTheOpeningSequenceRunsAndNeverPartOfIt() async throws {
        let name = try riderName()
        let clock = FakeClock(now: evening)
        let harness = Harness(clock: clock.bikeClock)
        harness.defaults.set(true, forKey: OpeningSequenceSettings.standard.runsAfterConnectingKey)
        harness.connect()
        harness.notify(speedAndRPM)
        #expect(harness.service.isOpeningSequenceActive)
        #expect(harness.service.riderNameRefusal == .busy)
        #expect(throws: BikeWriteError.busy) { try harness.service.sendRiderName(name) }
        await clock.advance(by: .seconds(10))
        #expect(!harness.service.isOpeningSequenceActive)
        #expect(!harness.transport.writes.contains { $0.bytes.first == 0x4D })
    }

    @Test func theMockLogsTheMaskedLineAndTouchesNoTransport() throws {
        let name = try riderName()
        let telemetry = BikeTelemetry(speedKmh: 0, rpm: 1500, gear: nil)
        let mock = MockBikeService(status: BikeStatus(connection: .connected, telemetry: telemetry))
        let transport = FakeTransport()
        let real = BLEBikeService(transport: transport, rememberedPeripheralKey: "bike")
        let selector = BikeServiceSelector(mock: mock, real: real, source: .mock)
        #expect(selector.riderNameRefusal == nil)
        try selector.sendRiderName(name)
        #expect(transport.commands.isEmpty)
        #expect(selector.lastRiderNameSentAt != nil)
        #expect(throws: BikeWriteError.tooSoon) { try selector.sendRiderName(name) }
    }

    @Test func theMockRefusesWhenNotConnected() throws {
        let name = try riderName()
        let mock = MockBikeService(status: .disconnected)
        #expect(mock.riderNameRefusal == .notConnected)
        #expect(throws: BikeWriteError.notConnected) { try mock.sendRiderName(name) }
    }
}
