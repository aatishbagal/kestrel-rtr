import BikeKit
import BikeProtocol
import Foundation
import Testing
@testable import Kestrel

@MainActor
private final class RecordingTransport: BikeTransport {
    var onEvent: ((BikeTransportEvent) -> Void)?
    let radioState = BikeRadioState.poweredOn
    private(set) var written: [(BikeCharacteristicID, [UInt8])] = []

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
        written.append((characteristic, record.bytes))
    }
}

@MainActor
@Suite struct WriteTrialExportTests {
    private let bike = UUID()

    private func connectedService(transport: RecordingTransport, window: Duration) -> BLEBikeService {
        let suite = "WriteTrialExportTests.\(UUID().uuidString)"
        let service = BLEBikeService(
            transport: transport,
            defaults: UserDefaults(suiteName: suite)!,
            rememberedPeripheralKey: "bike",
            listeningWindow: window,
            phoneStatusGap: .milliseconds(5)
        )
        service.start()
        service.scan()
        transport.onEvent?(.discovered(BikeAdvertisement(id: bike, name: "TVS123456", rssi: -60)))
        service.connect(to: service.advertisements[0])
        transport.onEvent?(.connected(bike))
        transport.onEvent?(.discoveredGATT(bike, .success([
            BikeGATTService(uuid: BLEBikeService.n112Service, characteristics: [
                BikeGATTCharacteristic(uuid: BLEBikeService.notifyCharacteristic.characteristic, properties: .notify),
                BikeGATTCharacteristic(uuid: BikeWritePolicy.characteristic.characteristic, properties: .writeWithoutResponse),
            ]),
        ])))
        transport.onEvent?(.notifyStateChanged(bike, BLEBikeService.notifyCharacteristic, .success(true)))
        return service
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func exportCarriesEachSessionsWritesChunksNotesAndDisconnectReason() async throws {
        let transport = RecordingTransport()
        let service = connectedService(transport: transport, window: .milliseconds(300))
        service.send(try #require(service.plan(.deviceName, networkClass: .zero)))
        await waitUntil { service.activeWindow != nil }
        let uniqueID: [UInt8] = [0x55, 0x01, 0x02, 0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6]
        transport.onEvent?(.valueUpdated(bike, BLEBikeService.notifyCharacteristic, .success([0x41, 0x2A, 0x00])))
        transport.onEvent?(.valueUpdated(bike, BLEBikeService.notifyCharacteristic, .success(uniqueID)))
        let session = try #require(service.openSession)
        service.setObservation(
            BikeTrialObservation(bluetoothIcon: .yes, telemetryStarted: .no, connectionMessage: .yes, greeting: .no, batteryIndicator: .unknown),
            for: .deviceName,
            inSession: session.id
        )
        transport.onEvent?(.disconnected(bike, BikeTransportError(message: "CBErrorDomain 6: The connection has timed out unexpectedly.", isConnectionTimeout: true)))

        let export = CaptureExport(entries: [], source: .real, trialSessions: service.trialSessions)
        let document = try CaptureExport.decoder.decode(CaptureExport.Document.self, from: export.data())
        #expect(document.containsRealBikeData)
        #expect(!document.synthetic)
        #expect(document.source == .realBike)
        #expect(!document.app.version.isEmpty && !document.app.build.isEmpty)

        let written = try #require(document.writeTrial.first)
        #expect(written.source == .realBike)
        #expect(written.networkClassSent.isEmpty)
        #expect(written.writes.map(\.step) == ["V"])
        #expect(written.writes.first?.hex == "56 4B 65 73 74 72 65 6C 24")
        #expect(written.writes.first?.characteristic == BikeWritePolicy.characteristic.characteristic)
        #expect(written.writes.first?.sent == true)
        #expect(written.windows.map(\.afterStep) == ["V"])
        #expect(written.windows.first?.cutShort == true)
        #expect(written.received.map(\.window) == [1, 1])
        #expect(written.received.first?.hex == "41 2A 00")
        #expect(written.received.last?.hex == "55 XX XX XX XX XX XX XX XX")
        #expect(written.received.last?.redacted == false)
        #expect(written.decodedFields.contains { $0.tag == "41" && $0.rawHex == "41 2A 00" && $0.value == "Speed 42 km/h" })
        #expect(written.decodedFields.contains { $0.tag == "55" && $0.rawHex == nil && $0.redacted && $0.value == "Unique ID, hidden" })
        #expect(written.ownerNotes.first?.step == "V")
        #expect(written.ownerNotes.first?.bluetoothIconOnCluster == .yes)
        #expect(written.ownerNotes.first?.telemetryStarted == .no)
        #expect(written.ownerNotes.first?.connectionMessageOnCluster == .yes)
        #expect(written.ownerNotes.first?.greetingOnCluster == .no)
        #expect(written.ownerNotes.first?.batteryIndicatorOnCluster == .unknown)
        #expect(written.connectedSeconds > 0 && written.connectedSeconds < 60)
        #expect(written.disconnectReason == "Disconnected by the bike: CBError 6, timed out (the bike went silent or ignition was turned off)")

        let json = String(decoding: try export.data(), as: UTF8.self)
        #expect(!json.contains("A1 B2 C3"))
        let unredacted = CaptureExport(entries: [], redactsIdentifiers: false, source: .real, trialSessions: service.trialSessions)
        let unredactedJSON = String(decoding: try unredacted.data(), as: UTF8.self)
        #expect(!unredactedJSON.contains("A1"))
        #expect(unredactedJSON.contains("55 XX XX XX XX XX XX XX XX"))
        #expect(!json.contains(bike.uuidString))
        #expect(transport.written.allSatisfy { $0.0 == BikeWritePolicy.characteristic })
    }

    @Test func exportRecordsBothNetworkClassesWhenTried() async throws {
        let transport = RecordingTransport()
        let service = connectedService(transport: transport, window: .milliseconds(20))
        for (step, value) in [(BikeWriteStep.deviceName, BikeTrialNetworkClass.zero), (.phoneStatus, .zero), (.phoneStatus, .three)] {
            service.send(try #require(service.plan(step, networkClass: value)))
            await waitUntil { service.sendingStep == nil && service.activeWindow == nil }
        }
        let document = CaptureExport(entries: [], source: .real, trialSessions: service.trialSessions).document
        #expect(document.writeTrial.first?.networkClassSent == [0, 3])
        #expect(document.writeTrial.first?.writes.map(\.step) == ["V", "X", "X", "X", "X", "X", "X"])
        #expect(document.writeTrial.first?.writes.last?.hex == "58 00 04 00 00 03")
    }

    @Test func confirmationShowsTheExactBytesAndCharacteristic() async throws {
        let transport = RecordingTransport()
        let service = connectedService(transport: transport, window: .milliseconds(20))
        let first = try #require(service.plan(.deviceName, networkClass: .three))
        #expect(WriteTrialBlock.confirmationMessage(for: first) == "Characteristic 00005502-D102-11E1-9B23-000240198212, write without response.\n\n56 4B 65 73 74 72 65 6C 24")
        service.send(first)
        await waitUntil { service.activeWindow == nil && service.sendingStep == nil }
        let phone = try #require(service.plan(.phoneStatus, networkClass: .three))
        #expect(WriteTrialBlock.confirmationMessage(for: phone) == "Characteristic 00005502-D102-11E1-9B23-000240198212, write without response.\n\n58 00 04 00 00 03\nSent 3 times, 200 ms apart.")
    }

    @Test func mockSourceNeverExposesAWrite() {
        let selector = KestrelBikeService(mock: MockBikeService(status: .disconnected), real: BLEBikeService(transport: RecordingTransport(), rememberedPeripheralKey: "bike"), source: .mock)
        selector.start()
        #expect(!selector.real.isWriteTrialAvailable)
        #expect(selector.real.plan(.deviceName, networkClass: .zero) == nil)
        #expect(throws: BikeWriteError.realSourceNotActive) { try selector.real.write(.deviceName) }
        selector.stop()
    }

    @Test func mockOnlyExportHasNoWriteTrial() {
        let document = CaptureExport(entries: []).document
        #expect(document.writeTrial.isEmpty)
        #expect(document.synthetic)
        #expect(document.source == .mock)
    }
}
