import BikeKit
import BikeProtocol
import Foundation
import Testing
@testable import Kestrel

@MainActor
private final class RecordingTransport: BikeTransport {
    var onEvent: ((BikeTransportEvent) -> Void)?
    let radioState = BikeRadioState.poweredOn
    private(set) var writes: [[UInt8]] = []

    func activate() {}
    func startScan() {}
    func stopScan() {}
    func connect(_ peripheral: UUID) -> Bool { true }
    func retrieve(_ peripheral: UUID) -> Bool { true }
    func cancelConnection(_ peripheral: UUID) {}
    func discoverGATT(_ peripheral: UUID) {}
    func enableNotifications(_ peripheral: UUID, for characteristic: BikeCharacteristicID) {}
    func read(_ peripheral: UUID, _ characteristic: BikeCharacteristicID) {}
    func canSendWriteWithoutResponse(_ peripheral: UUID) -> Bool { true }
    func write(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, type: BikeWriteType, on peripheral: UUID) throws(BikeWriteError) {
        writes.append(record.bytes)
    }
}

private let gatt = [
    BikeGATTService(uuid: BLEBikeService.n112Service, characteristics: [
        BikeGATTCharacteristic(uuid: BLEBikeService.notifyCharacteristic.characteristic, properties: .notify),
        BikeGATTCharacteristic(uuid: BikeWritePolicy.characteristic.characteristic, properties: .writeWithoutResponse),
    ]),
]

@MainActor
@Suite struct RiderNameExportTests {
    // A placeholder name: no real name appears in the repository.
    private let typed = "Test Rider"

    @Test func anExportWithAnMWriteHoldsNeitherTheNameNorItsBytes() async throws {
        let id = UUID()
        let defaults = UserDefaults(suiteName: "RiderNameExportTests.\(UUID().uuidString)")!
        defaults.set(id.uuidString, forKey: "bike")
        let transport = RecordingTransport()
        let service = BLEBikeService(transport: transport, defaults: defaults, rememberedPeripheralKey: "bike")
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        let traffic = service.trafficUpdates()
        let follow = Task {
            for await entry in traffic {
                capture.record(entry)
            }
        }
        service.start()
        service.reconnect()
        transport.onEvent?(.connected(id))
        transport.onEvent?(.discoveredGATT(id, .success(gatt)))
        transport.onEvent?(.notifyStateChanged(id, BLEBikeService.notifyCharacteristic, .success(true)))
        transport.onEvent?(.valueUpdated(id, BLEBikeService.notifyCharacteristic, .success([0x41, 0x00, 0x00, 0x52, 0x05, 0xDC, 0x56, 0x02])))

        let name = try RiderName(validating: typed)
        try service.sendRiderName(name)
        #expect(transport.writes == [N112Builders.riderName(name)])
        service.setRiderNameObservation(RiderNameObservation(greetingAfterM: .shown, greetingMatchesName: .yes), inSession: try #require(service.openSession?.id))

        for _ in 0..<100 where !capture.allEntries.contains(where: { $0.direction == .sent }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        follow.cancel()
        capture.flushPendingEntries()

        for redacts in [true, false] {
            let export = CaptureExport(entries: capture.entries, redactsIdentifiers: redacts, source: .real, trialSessions: service.trialSessions)
            let json = String(decoding: try export.data(), as: UTF8.self)
            let nameBytes = Packet.hex(Array(typed.utf8))
            #expect(!json.contains(typed))
            #expect(!json.contains("Test"))
            #expect(!json.contains(nameBytes))
            #expect(!json.contains("54 65 73 74"))
            #expect(!json.contains(Packet.hex(N112Builders.riderName(name))))
            #expect(json.contains("M record sent (rider name, 10 characters)"))

            let document = try CaptureExport.decoder.decode(CaptureExport.Document.self, from: export.data())
            let sent = try #require(document.entries.first { $0.direction == .sent })
            #expect(sent.hex == "4D XX XX XX XX XX XX XX XX XX XX 24")
            let session = try #require(document.writeTrial.last)
            #expect(session.writes.map(\.hex) == ["4D XX XX XX XX XX XX XX XX XX XX 24"])
            #expect(session.writes.map(\.step) == ["M"])
            #expect(session.writes.map(\.openingSequence) == [false])
            #expect(session.ownerNotes.isEmpty)
            #expect(session.riderNameNotes == .init(greetingAfterM: .shown, greetingMatchesName: .yes))
        }
    }

    @Test func notesAreLeftOutOfSessionsWithoutASend() throws {
        let document = CaptureExport(entries: [], trialSessions: []).document
        #expect(document.writeTrial.isEmpty)
        let json = String(decoding: try CaptureExport(entries: [], trialSessions: []).data(), as: UTF8.self)
        #expect(!json.contains("riderNameNotes"))
    }

    @Test func theMockLogsTheSameMaskedLine() async throws {
        let mock = MockBikeService(status: BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 1500, gear: nil)))
        let traffic = mock.trafficUpdates()
        var iterator = traffic.makeAsyncIterator()
        try mock.sendRiderName(try RiderName(validating: typed))
        let entry = try #require(await iterator.next())
        #expect(entry.note.hasPrefix("M record sent (rider name, 10 characters)"))
        #expect(entry.origin == .mock)
        #expect(BikeIdentifierMask.hex(entry.bytes ?? [], masking: entry.maskedOffsets) == "4D XX XX XX XX XX XX XX XX XX XX 24")
        #expect(!(entry.bytes ?? []).contains(0x54))
    }

    @Test func theSettingsConfirmationShowsTheTextAndExactBytes() throws {
        let message = ClusterGreetingSection.confirmationMessage(for: try RiderName(validating: "Rider"))
        #expect(message.contains("Text: Rider"))
        #expect(message.contains("Bytes: 4D 52 69 64 65 72 24"))
        #expect(message.contains("This replaces the name stored on the cluster. Kestrel cannot read the old name back."))
        #expect(ClusterGreetingSection.problem("") == nil)
        #expect(ClusterGreetingSection.problem("Rider$") == .forbiddenCharacters)
        #expect(ClusterGreetingSection.problem("Rider") == nil)
    }
}

// R.3: about 24 entries a second reached the log and it fell up to 18 s behind with the Developer screen
// open. These check the logic only: entries are batched, nothing is lost, and order and sequence numbers
// are kept. They cannot show the on-device UI lag is gone.
@MainActor
@Suite struct LogBatchingTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // Waits for the batch itself rather than a fixed time: a busy machine can run the flush seconds late.
    private func waitForEntries(_ count: Int, in capture: PacketCapture) async throws {
        for _ in 0..<1_000 where capture.entries.count < count {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func entriesArriveInBatchesWithTheirOrderTimesAndSequence() async throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        for index in 0..<48 {
            capture.record(BikeTrafficEntry(date: start.addingTimeInterval(Double(index) / 24), direction: .received, bytes: [0x56, 0x02], note: "Entry \(index)", origin: .realBike))
        }
        #expect(capture.entries.isEmpty)
        #expect(capture.allEntries.count == 48)
        try await waitForEntries(48, in: capture)
        #expect(capture.entries.count == 48)
        #expect(capture.batchCount == 1)
        #expect(capture.entries.map(\.note) == (0..<48).map { "Entry \($0)" })
        #expect(capture.entries.map(\.date) == (0..<48).map { start.addingTimeInterval(Double($0) / 24) })
        let ids = capture.entries.map(\.id)
        let firstID = try #require(ids.first)
        #expect(ids == Array(firstID..<(firstID + 48)))
    }

    @Test func kestrelsOwnLinesComeAfterTheWaitingBatch() {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        capture.record(BikeTrafficEntry(date: start, direction: .event, note: "From the bike", origin: .mock))
        capture.send([NavigationMessage(pictogramID: 7).packet], note: "Manual")
        #expect(capture.entries.map(\.note) == ["From the bike", "Manual"])
        #expect(capture.entries[0].id < capture.entries[1].id)
    }

    // Three seconds at the real rate (24 entries a second, one every 42 ms): the list is never more than one
    // batch behind what has been recorded. This is the log's own logic, without the SwiftUI list drawing it.
    @Test func atTheRealRateTheListStaysWithinOneBatch() async throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        var largestGap = 0
        for index in 0..<(24 * 3) {
            capture.record(BikeTrafficEntry(date: start.addingTimeInterval(Double(index) / 24), direction: .received, bytes: [0x56, 0x02], note: "Entry \(index)", origin: .realBike))
            largestGap = max(largestGap, capture.allEntries.count - capture.entries.count)
            try await Task.sleep(for: .milliseconds(42))
        }
        try await waitForEntries(24 * 3, in: capture)
        #expect(capture.entries.count == 24 * 3)
        #expect(largestGap <= 12)
    }

    // Two minutes of entries at the real rate, delivered faster than real time to keep the test short: every
    // entry is kept, in order, and the list changes at most a few times a second of wall time.
    @Test func twoMinutesOfEntriesAreKeptWithFewListChanges() async throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        let total = 24 * 120
        let clockStart = ContinuousClock.now
        for index in 0..<total {
            capture.record(BikeTrafficEntry(date: start.addingTimeInterval(Double(index) / 24), direction: .received, bytes: [0x45, 0x00, 0x56, 0x02], note: "Entry \(index)", origin: .realBike))
            if index % 24 == 23 {
                // One second of entries, delivered in about 12 ms of wall time to keep the test short.
                try await Task.sleep(for: .milliseconds(12))
            }
        }
        try await waitForEntries(total, in: capture)
        let elapsed = ContinuousClock.now - clockStart
        #expect(capture.entries.count == total)
        #expect(capture.entries.last?.note == "Entry \(total - 1)")
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        #expect(Double(capture.batchCount) <= seconds * 4 + 2)
    }
}
