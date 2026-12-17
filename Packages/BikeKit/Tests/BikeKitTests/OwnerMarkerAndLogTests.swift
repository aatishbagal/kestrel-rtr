import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

private let morning = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9, minute: 30, second: 0))!

@MainActor
@Suite struct OwnerMarkerTests {
    @Test func markersAreLoggedWithTheirTimeAndNeverReachTheTransport() async {
        let clock = FakeClock(now: morning)
        let harness = Harness(clock: clock.bikeClock)
        harness.service.mark(.ignitionOn)
        harness.connect()
        await clock.advance(by: .seconds(2))
        harness.service.mark(.modeSport)
        harness.service.mark(.sideStandUp)
        #expect(harness.service.markers.map(\.marker) == [.ignitionOn, .modeSport, .sideStandUp])
        #expect(harness.service.markers.map(\.date) == [morning, morning.addingTimeInterval(2), morning.addingTimeInterval(2)])
        let entry = await harness.waitForTraffic { $0.marker == .sideStandUp }
        #expect(entry?.note == "Owner marker: Side stand up")
        #expect(entry?.direction == .event)
        #expect(entry?.date == morning.addingTimeInterval(2))
        #expect(harness.traffic.filter { $0.marker != nil }.count == 3)
        #expect(harness.transport.writes.isEmpty)
        #expect(!harness.transport.commands.contains { if case .write = $0 { true } else { false } })
        #expect(harness.service.phase == .connected)
        harness.service.disconnect()
    }

    @Test func everyMarkerHasAFixedTitleAndNoFreeText() {
        #expect(OwnerMarker.allCases.map(\.title) == [
            "Engine started", "Engine stopped", "Side stand up", "Side stand down", "Ignition on", "Ignition off",
            "Mode Urban", "Mode Sport", "Mode Rain", "Mode other", "Light on", "Light off", "Clock checked", "Dash bars changed",
        ])
    }
}

@MainActor
@Suite struct StreamChangeTests {
    @Test func heartbeatClusterEventAndGearChangesAreLoggedOncePerChange() async throws {
        let clock = FakeClock(now: morning)
        let harness = Harness(clock: clock.bikeClock)
        harness.connect()
        harness.notify([0x56, 0x01, 0x45, 0x00, 0x56, 0x01])
        harness.notify([0x50, 0x00, 0x57, 0xF7])
        await clock.advance(by: .seconds(1))
        harness.notify([0x57, 0x30, 0x56, 0x01])
        harness.notify([0x56, 0x02])
        harness.notify([0x56, 0x02, 0x56, 0x02])
        await clock.advance(by: .seconds(1))
        harness.notify([0x50, 0x01, 0x56, 0x02])
        harness.notify([0x50, 0x01])
        harness.notify([0x57, 0xF0])
        _ = await harness.waitForTraffic { $0.note == "Cluster event 30 to F0" }
        let changes = harness.traffic.map(\.note).filter { note in
            ["Heartbeat ", "Cluster event ", "Gear "].contains { note.hasPrefix($0) }
        }
        #expect(changes == ["Cluster event F7 to 30", "Heartbeat 01 to 02 (riding mode Urban to Sport)", "Gear 00 to 01", "Cluster event 30 to F0"])
        #expect(harness.service.watchedValues[.heartbeat] == BLEBikeService.WatchedValue(payload: [0x02], changedAt: morning.addingTimeInterval(1)))
        #expect(harness.service.watchedValues[.gear]?.changedAt == morning.addingTimeInterval(2))
        #expect(harness.service.watchedValues[.clusterEvent]?.hex == "F0")
        #expect(harness.service.watchedValues[.warning] == nil)
        #expect(harness.service.fields[.heartbeat]?.value == "Riding mode Sport")
        #expect(!harness.traffic.contains { $0.note == "Raw record 56" })
        #expect(harness.transport.writes.count == 0)
        harness.service.disconnect()
        #expect(harness.service.watchedValues[.heartbeat] != nil)
    }

    @Test func aNewConnectionStartsFromItsOwnFirstValue() async {
        let harness = Harness()
        harness.connect()
        harness.notify([0x56, 0x01])
        harness.service.disconnect()
        harness.service.reconnect()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        harness.notify([0x56, 0x02])
        harness.notify([0x56, 0x02])
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!harness.traffic.contains { $0.note.hasPrefix("Heartbeat ") })
        #expect(harness.service.watchedValues[.heartbeat]?.payload == [0x02])
        harness.service.disconnect()
    }
}

@MainActor
@Suite struct ScanAndSessionLogTests {
    @Test func everyScanStopIsLoggedWithItsReason() async throws {
        let harness = Harness(scanTimeout: .milliseconds(20))
        harness.service.scan()
        harness.service.stopScan()
        #expect(await harness.waitForTraffic { $0.note == "Scan stopped (owner): 0 bike(s) found" } != nil)

        harness.scanAndFind()
        harness.service.connect(to: harness.service.advertisements[0])
        #expect(await harness.waitForTraffic { $0.note == "Scan stopped (connect): 1 bike(s) found" } != nil)
        harness.service.disconnect()

        harness.service.scan()
        let timeout = await harness.waitForTraffic { $0.note.hasPrefix("Scan stopped (timeout) after") }
        #expect(timeout?.note.hasSuffix(": 0 bike(s) found") == true)

        harness.service.scan()
        harness.transport.send(.radioStateChanged(.poweredOff))
        #expect(await harness.waitForTraffic { $0.note == "Scan stopped (Bluetooth off): 0 bike(s) found" } != nil)
        harness.transport.send(.radioStateChanged(.poweredOn))

        harness.service.scan()
        harness.service.stop()
        #expect(await harness.waitForTraffic { $0.note == "Scan stopped (source switch): 0 bike(s) found" } != nil)
        let stops = harness.traffic.filter { $0.note.hasPrefix("Scan stopped") }.count
        let starts = harness.traffic.filter { $0.note.hasPrefix("Scan started") }.count
        #expect(stops == starts)
    }

    @Test func aStoppedScanThatWasNotRunningLogsNothing() async {
        let harness = Harness()
        harness.service.stopScan()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!harness.traffic.contains { $0.note.hasPrefix("Scan stopped") })
    }

    @Test func eachSessionKeepsTheSecondsFromItsLastRecordToTheDisconnect() async throws {
        let clock = FakeClock(now: morning)
        let harness = Harness(clock: clock.bikeClock)
        harness.connect()
        #expect(harness.service.openSession?.secondsFromLastRecordToDisconnect == nil)
        await clock.advance(by: .seconds(1))
        harness.notify([0x56, 0x01])
        await clock.advance(by: .milliseconds(75))
        harness.notify([0x56, 0x01])
        await clock.advance(by: .milliseconds(2030))
        harness.transport.send(.disconnected(bikeID, BikeTransportError(message: "timeout", isConnectionTimeout: true, cbErrorCode: 6)))
        let session = try #require(harness.service.trialSessions.last)
        #expect(session.lastRecordAt == morning.addingTimeInterval(1.075))
        #expect(session.secondsFromLastRecordToDisconnect.map { abs($0 - 2.03) < 0.0001 } == true)

        harness.service.reconnect()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        harness.service.disconnect()
        #expect(harness.service.trialSessions.last?.secondsFromLastRecordToDisconnect == nil)
    }

    @Test func notesForAnEarlierConnectionStayEditableAfterALaterOne() async throws {
        let clock = FakeClock(now: morning)
        let harness = Harness(clock: clock.bikeClock)
        harness.defaults.set(true, forKey: OpeningSequenceSettings.standard.runsAfterConnectingKey)
        harness.connect()
        await clock.advance(by: .seconds(5))
        harness.service.disconnect()
        harness.service.reconnect()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        await clock.advance(by: .seconds(5))
        harness.service.disconnect()

        let first = try #require(harness.service.trialSessions.first)
        #expect(harness.service.trialSessions.count == 2)
        let notes = OpeningSequenceObservation(
            connectionMessage: .init(answer: .yes, timing: .withStart),
            greeting: .init(answer: .yes, timing: .afterStart),
            greetingWithoutM: .yes,
            greetingContent: .appText,
            bluetoothIcon: .init(answer: .no),
            batteryIndicator: .init(answer: .yes)
        )
        harness.service.setOpeningSequenceObservation(notes, inSession: first.id)
        #expect(harness.service.trialSessions.first?.openingSequence?.observation == notes)
        #expect(harness.service.trialSessions.last?.openingSequence?.observation == OpeningSequenceObservation())
        #expect(OpeningSequenceGreetingContent.allCases.map(\.title) == ["Unknown", "Kestrel's last M text", "Another name", "None"])
        #expect(!harness.transport.writes.contains { $0.bytes.first == 0x4D })
    }
}
