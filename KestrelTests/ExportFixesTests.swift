import BikeKit
import Foundation
import SwiftUI
import Testing
@testable import Kestrel

@MainActor
private final class SilentTransport: BikeTransport {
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

// Time moves only when a test moves it. Sleeps never finish, so no timer fires.
@MainActor
private final class HandClock {
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    var bikeClock: BikeClock {
        BikeClock(now: { self.now }, sleep: { _ in try await Task.sleep(for: .seconds(3_600)) })
    }

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

private let gatt = [
    BikeGATTService(uuid: BLEBikeService.n112Service, characteristics: [
        BikeGATTCharacteristic(uuid: BLEBikeService.notifyCharacteristic.characteristic, properties: .notify),
        BikeGATTCharacteristic(uuid: BikeWritePolicy.characteristic.characteristic, properties: .writeWithoutResponse),
    ]),
]

@MainActor
@Suite struct ExportFixesTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func entriesAreSortedByTimeAndKeepTheirLogOrderAsASequence() throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        capture.record(BikeTrafficEntry(date: start.addingTimeInterval(2), direction: .event, note: "A", origin: .realBike))
        capture.record(BikeTrafficEntry(date: start.addingTimeInterval(1), direction: .event, note: "B", origin: .realBike))
        capture.record(BikeTrafficEntry(date: start.addingTimeInterval(1), direction: .event, note: "C", origin: .realBike))
        capture.record(BikeTrafficEntry(date: start, direction: .event, note: "D", origin: .realBike))
        capture.flushPendingEntries()
        let document = try CaptureExport.decoder.decode(CaptureExport.Document.self, from: CaptureExport(entries: capture.entries).data())
        #expect(document.entries.map(\.note) == ["D", "B", "C", "A"])
        let first = try #require(capture.entries.first?.id)
        #expect(document.entries.map(\.sequence) == [3, 1, 2, 0].map { first + $0 })
        #expect(zip(document.entries, document.entries.dropFirst()).allSatisfy { $0.timestamp <= $1.timestamp })
    }

    @Test func ownerMarkersAreTaggedInTheExport() throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        let transport = SilentTransport()
        let clock = HandClock()
        let service = BLEBikeService(transport: transport, defaults: UserDefaults(suiteName: "ExportFixesTests.\(UUID().uuidString)")!, rememberedPeripheralKey: "bike", clock: clock.bikeClock)
        service.start()
        capture.record(BikeTrafficEntry(date: start, direction: .event, note: "Scan started", origin: .realBike))
        capture.record(BikeTrafficEntry(date: start.addingTimeInterval(1), direction: .event, note: "Owner marker: Mode Rain", origin: .realBike, marker: .modeRain))
        service.mark(.clockChecked)
        capture.flushPendingEntries()
        let document = CaptureExport(entries: capture.entries, source: .real).document
        #expect(document.entries.map(\.ownerMarker) == [nil, .modeRain])
        #expect(document.entries.last?.note == "Owner marker: Mode Rain")
        #expect(service.markers.map(\.marker) == [.clockChecked])
        #expect(transport.writes.isEmpty)
        let json = String(decoding: try CaptureExport(entries: capture.entries).data(), as: UTF8.self)
        #expect(json.contains("\"ownerMarker\" : \"modeRain\""))
    }

    @Test func aManualConnectionHasATimingRowWithConnectedAndSilentSeconds() throws {
        let id = UUID()
        let clock = HandClock()
        let defaults = UserDefaults(suiteName: "ExportFixesTests.\(UUID().uuidString)")!
        defaults.set(id.uuidString, forKey: "bike")
        defaults.set(true, forKey: BikeConnectionSettings.standard.pairedKey)
        defaults.set(false, forKey: BikeConnectionSettings.standard.connectsAutomaticallyKey)
        let transport = SilentTransport()
        let service = BLEBikeService(transport: transport, defaults: defaults, rememberedPeripheralKey: "bike", clock: clock.bikeClock)
        service.start()
        let manager = BikeConnectionManager(service: service, source: .real, defaults: defaults, clock: clock.bikeClock)
        manager.start()

        service.reconnect()
        clock.advance(0.9)
        transport.onEvent?(.connected(id))
        clock.advance(0.05)
        transport.onEvent?(.discoveredGATT(id, .success(gatt)))
        clock.advance(0.06)
        transport.onEvent?(.notifyStateChanged(id, BLEBikeService.notifyCharacteristic, .success(true)))
        clock.advance(2)
        transport.onEvent?(.valueUpdated(id, BLEBikeService.notifyCharacteristic, .success([0x56, 0x01])))
        clock.advance(2.03)
        transport.onEvent?(.disconnected(id, BikeTransportError(message: "timeout", isConnectionTimeout: true, cbErrorCode: 6)))

        let export = CaptureExport(entries: [], exportedAt: clock.now, source: .real, trialSessions: service.trialSessions, connectionHistory: manager.history, connectionTimings: manager.timings)
        let document = try CaptureExport.decoder.decode(CaptureExport.Document.self, from: export.data())
        let connection = try #require(document.connectionManager?.connections.last)
        #expect(connection.kind == .manual)
        #expect(connection.secondsRequestToLink == 0.9)
        #expect(connection.secondsLinkToDiscovery == 0.05)
        #expect(connection.secondsDiscoveryToNotify == 0.06)
        #expect(connection.firstRecordAt != nil)
        #expect(connection.secondsConnected == 4.03)
        #expect(connection.secondsFromLastRecordToDisconnect == 2.03)
        #expect(connection.endedBecause?.contains("CBError 6") == true)
        #expect(document.connectionManager?.pairingNotifyTimeoutSeconds == 60)
        #expect(document.connectionManager?.pairingPromptDelaySeconds == 3)
        let session = try #require(document.writeTrial.last)
        #expect(session.secondsFromLastRecordToDisconnect == 2.03)
        #expect(session.usedGapMilliseconds == nil)
        #expect(session.defaultGapMilliseconds == 500)
        #expect(transport.writes.isEmpty)
        #expect(!String(decoding: try export.data(), as: UTF8.self).contains(id.uuidString))
    }

    @Test func notesFilledInAfterALaterConnectionAreExported() throws {
        let id = UUID()
        let clock = HandClock()
        let defaults = UserDefaults(suiteName: "ExportFixesTests.\(UUID().uuidString)")!
        defaults.set(id.uuidString, forKey: "bike")
        let transport = SilentTransport()
        let service = BLEBikeService(transport: transport, defaults: defaults, rememberedPeripheralKey: "bike", clock: clock.bikeClock)
        service.start()
        for _ in 0..<2 {
            service.reconnect()
            transport.onEvent?(.connected(id))
            transport.onEvent?(.discoveredGATT(id, .success(gatt)))
            transport.onEvent?(.notifyStateChanged(id, BLEBikeService.notifyCharacteristic, .success(true)))
            service.runOpeningSequence(try #require(service.openingSequencePlan()))
            clock.advance(10)
            service.disconnect()
        }
        let first = try #require(service.trialSessions.first)
        service.setOpeningSequenceObservation(OpeningSequenceObservation(greeting: .init(answer: .yes), greetingContent: .anotherName), inSession: first.id)
        let document = CaptureExport(entries: [], source: .real, trialSessions: service.trialSessions).document
        #expect(document.writeTrial.count == 2)
        #expect(document.writeTrial.first?.openingSequence?.ownerNotes.greetingShows == .anotherName)
        #expect(document.writeTrial.first?.openingSequence?.ownerNotes.greetingOnCluster.seen == .yes)
        #expect(document.writeTrial.last?.openingSequence?.ownerNotes.greetingShows == .unknown)
    }

    @Test func thePairingLineShowsOnlyWhileConnecting() {
        let now = start
        let pairing = BikeConnectionText.home(.enablingNotify, status: .disconnected, lastKnown: nil, isStalled: false, showsPairingPrompt: true, now: now)
        #expect(pairing.title == "Complete the pairing process")
        #expect(!pairing.isActive)
        #expect(BikeConnectionText.home(.discovering, status: .disconnected, lastKnown: nil, isStalled: false, now: now).title == "Connecting")
        #expect(BikeConnectionText.home(.live, status: .disconnected, lastKnown: nil, isStalled: false, showsPairingPrompt: true, now: now).title == "Connected")
        let settings = BikeConnectionText.settings(.discovering, isStalled: false, showsPairingPrompt: true)
        #expect(settings == .init(status: "Connecting", note: "Complete the pairing process", isActive: false))
        #expect(BikeConnectionText.settings(.enablingNotify, isStalled: false).note == nil)
    }

    // Choosing the real bike on a device without usable Bluetooth falls back to demo data; the note says why.
    @Test func demoFallbackIsExplainedOnlyWhenBluetoothIsUnsupported() {
        #expect(BikeConnectionText.demoFallbackNote(source: .mock, radio: .unsupported)?.contains("stays on demo data") == true)
        #expect(BikeConnectionText.demoFallbackNote(source: .real, radio: .unsupported) == nil)
        for radio: BikeRadioState? in [nil, .unknown, .poweredOn, .poweredOff, .unauthorized, .resetting] {
            #expect(BikeConnectionText.demoFallbackNote(source: .mock, radio: radio) == nil)
        }
    }

    @Test func scenePhasesReachTheManagerAsActivity() {
        #expect(KestrelApp.activity(for: .active) == .active)
        #expect(KestrelApp.activity(for: .inactive) == .inactive)
        #expect(KestrelApp.activity(for: .background) == .background)
    }

    @Test func theGapNoteSaysWhatIsProven() {
        #expect(OpeningSequenceBlock.gapNote == "500 ms is proven on this bike; shorter gaps are untested.")
        #expect(OpeningSequence.defaultGapMilliseconds == 500)
        #expect(OpeningSequence.gapRange == 100...1000)
    }
}
