import BikeKit
import BikeProtocol
import CoreTelephony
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

@MainActor
private final class FixedNetwork: PhoneNetworkReading {
    let technology: String?
    private(set) var reads = 0

    init(_ technology: String?) {
        self.technology = technology
    }

    func currentRadioAccessTechnology() -> String? {
        reads += 1
        return technology
    }
}

private let gatt = [
    BikeGATTService(uuid: BLEBikeService.n112Service, characteristics: [
        BikeGATTCharacteristic(uuid: BLEBikeService.notifyCharacteristic.characteristic, properties: .notify),
        BikeGATTCharacteristic(uuid: BikeWritePolicy.characteristic.characteristic, properties: .writeWithoutResponse),
    ]),
]

private typealias Notes = CaptureExport.Document.WriteTrialSession.PhoneStatusNotes

private let appPhoneSettings = ClusterPhoneStatusSettings(
    signalBarsKey: SettingsKeys.clusterSignalBars,
    networkTypeKey: SettingsKeys.clusterNetworkType,
    fiveGPolicyKey: SettingsKeys.clusterFiveGPolicy
)

@MainActor
@Suite struct ClusterPhoneStatusAppTests {
    @Test func theMappingUsesCoreTelephonysOwnValues() {
        #expect(CTRadioAccessTechnologyGPRS == PhoneRadioAccessTechnology.gprs)
        #expect(CTRadioAccessTechnologyEdge == PhoneRadioAccessTechnology.edge)
        #expect(CTRadioAccessTechnologyCDMA1x == PhoneRadioAccessTechnology.cdma1x)
        #expect(CTRadioAccessTechnologyWCDMA == PhoneRadioAccessTechnology.wcdma)
        #expect(CTRadioAccessTechnologyHSDPA == PhoneRadioAccessTechnology.hsdpa)
        #expect(CTRadioAccessTechnologyHSUPA == PhoneRadioAccessTechnology.hsupa)
        #expect(CTRadioAccessTechnologyCDMAEVDORev0 == PhoneRadioAccessTechnology.cdmaEVDORev0)
        #expect(CTRadioAccessTechnologyCDMAEVDORevA == PhoneRadioAccessTechnology.cdmaEVDORevA)
        #expect(CTRadioAccessTechnologyCDMAEVDORevB == PhoneRadioAccessTechnology.cdmaEVDORevB)
        #expect(CTRadioAccessTechnologyeHRPD == PhoneRadioAccessTechnology.eHRPD)
        #expect(CTRadioAccessTechnologyLTE == PhoneRadioAccessTechnology.lte)
        #expect(CTRadioAccessTechnologyNR == PhoneRadioAccessTechnology.nr)
        #expect(CTRadioAccessTechnologyNRNSA == PhoneRadioAccessTechnology.nrNSA)
    }

    @Test func theSettingsDefaultToTodaysBytes() {
        let defaults = UserDefaults(suiteName: "ClusterPhoneStatusAppTests.\(UUID().uuidString)")!
        let network = FixedNetwork(CTRadioAccessTechnologyLTE)
        #expect(appPhoneSettings.resolve(in: defaults, network: network).status.bytes == [0x58, 0x00, 0x04, 0x00, 0x00, 0x00])
        #expect(network.reads == 0)
    }

    @Test func theSettingsRowsUseTheirLabels() {
        #expect(ClusterSignalBarsSetting.allCases.map(ClusterPhoneStatusSection.signalTitle) == ["Off", "Fixed 1", "Fixed 2", "Fixed 3", "Fixed 4"])
        #expect(ClusterNetworkTypeSetting.allCases.map(\.title) == ["Off", "Automatic"])
        #expect(FiveGNetworkPolicy.allCases.map(ClusterPhoneStatusSection.fiveGTitle) == ["Show 5G as 4G (unverified)", "Show nothing on 5G"])
        #expect(PhoneStatusTestBlock.sentText(PhoneStatus.standard, source: .mock) == "Sent 58 00 04 00 00 00 (signal 0, battery 4, class 0) to the mock bike only. Nothing reached a real bike.")
    }

    @Test func theExportCarriesTheResolvedValuesTheTestsAndTheNotes() async throws {
        let id = UUID()
        let defaults = UserDefaults(suiteName: "ClusterPhoneStatusAppTests.\(UUID().uuidString)")!
        defaults.set(id.uuidString, forKey: "bike")
        defaults.set(100, forKey: OpeningSequenceSettings.standard.gapKey)
        defaults.set(3, forKey: appPhoneSettings.signalBarsKey)
        defaults.set(ClusterNetworkTypeSetting.automatic.rawValue, forKey: appPhoneSettings.networkTypeKey)
        let network = FixedNetwork(CTRadioAccessTechnologyNRNSA)
        let transport = RecordingTransport()
        let service = BLEBikeService(transport: transport, defaults: defaults, rememberedPeripheralKey: "bike", phoneStatusSettings: appPhoneSettings, phoneNetwork: network)
        service.start()
        service.reconnect()
        transport.onEvent?(.connected(id))
        transport.onEvent?(.discoveredGATT(id, .success(gatt)))
        transport.onEvent?(.notifyStateChanged(id, BLEBikeService.notifyCharacteristic, .success(true)))
        service.runOpeningSequence(try #require(service.openingSequencePlan()))
        for _ in 0..<300 where service.openingSequenceProgress != .finished {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(service.openingSequenceProgress == .finished)
        transport.onEvent?(.valueUpdated(id, BLEBikeService.notifyCharacteristic, .success([0x41, 0x00, 0x00, 0x52, 0x05, 0xDC])))
        try service.sendPhoneStatusTest(try #require(PhoneStatus(signal: 4, battery: 4, networkClass: .twoG)))
        #expect(transport.writes.filter { $0.first == 0x58 } == [
            [0x58, 0x03, 0x04, 0x00, 0x00, 0x03],
            [0x58, 0x03, 0x04, 0x00, 0x00, 0x03],
            [0x58, 0x03, 0x04, 0x00, 0x00, 0x03],
            [0x58, 0x04, 0x04, 0x00, 0x00, 0x01],
        ])
        #expect(network.reads == 1)

        let session = try #require(service.openSession)
        service.setOpeningSequenceObservation(OpeningSequenceObservation(phoneStatus: PhoneStatusObservation(signalBars: .none, networkType: .fourG, bluetoothIconSeenAfter: .afterStart)), inSession: session.id)
        service.setPhoneStatusTestObservation(PhoneStatusObservation(signalBars: .four, networkType: .twoG, bluetoothIconSeenAfter: .unknown), test: 1, inSession: session.id)

        let export = CaptureExport(entries: [], source: .real, trialSessions: service.trialSessions)
        let document = export.document
        let exported = try #require(document.writeTrial.first)
        let values = try #require(exported.openingSequence?.phoneStatus)
        #expect(values.hex == "58 03 04 00 00 03")
        #expect(values.signal == 3)
        #expect(values.battery == 4)
        #expect(values.networkClass == 3)
        #expect(values.signalSource == .setting)
        #expect(values.networkClassSource == .automatic)
        #expect(values.signalBarsSetting == .three)
        #expect(values.networkTypeSetting == .automatic)
        #expect(values.fiveGPolicy == .showAsFourG)
        #expect(exported.openingSequence?.ownerNotes.phoneStatus == Notes(dashShowsSignalBars: .none, dashShowsNetworkType: .fourG, bluetoothIconSeenAfter: .afterStart))
        #expect(exported.openingSequence?.sends.filter { $0.record.hasPrefix("X") }.map(\.hex) == Array(repeating: "58 03 04 00 00 03", count: 3))

        let tests = try #require(exported.phoneStatusTests)
        #expect(tests.count == 1)
        #expect(tests[0].hex == "58 04 04 00 00 01")
        #expect(tests[0].signal == 4)
        #expect(tests[0].networkClass == 1)
        #expect(tests[0].sent)
        #expect(tests[0].ownerNotes == Notes(dashShowsSignalBars: .four, dashShowsNetworkType: .twoG, bluetoothIconSeenAfter: .unknown))
        #expect(exported.networkClassSent == [3])

        let json = String(decoding: try export.data(), as: UTF8.self)
        #expect(!json.contains("CTRadio"))
        #expect(!json.contains("NRNSA"))
        let decoded = try CaptureExport.decoder.decode(CaptureExport.Document.self, from: export.data())
        #expect(decoded.writeTrial.first?.openingSequence?.phoneStatus == values)
        #expect(decoded.writeTrial.first?.phoneStatusTests?.map(\.hex) == ["58 04 04 00 00 01"])
    }

    // A capture exported before prompt 3.8 has none of the new keys and still decodes.
    @Test func anExportWithoutTheNewKeysStillDecodes() throws {
        let session = CaptureExport.Document.WriteTrialSession(
            session: 1,
            source: .realBike,
            app: .init(version: "0.18.1", build: "24"),
            startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
            endedAt: nil,
            connectedSeconds: 1,
            lastRecordAt: nil,
            secondsFromLastRecordToDisconnect: nil,
            defaultGapMilliseconds: 500,
            usedGapMilliseconds: nil,
            networkClassSent: [0],
            writes: [],
            windows: [],
            received: [],
            receivedDroppedOverLimit: 0,
            decodedFields: [],
            ownerNotes: [.init(step: "V", bluetoothIconOnCluster: .no, telemetryStarted: .no, connectionMessageOnCluster: .no, greetingOnCluster: .no, batteryIndicatorOnCluster: .no)],
            stoppedBecause: nil,
            disconnectReason: nil,
            runOpeningSequenceAfterConnecting: false,
            openingSequence: nil,
            streamHealth: nil
        )
        let document = CaptureExport.Document(
            synthetic: false,
            containsRealBikeData: true,
            identifiersRedacted: true,
            exportedAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
            app: .init(version: "0.18.1", build: "24"),
            source: .realBike,
            entries: [],
            writeTrial: [session],
            connectionManager: nil
        )
        let data = try CaptureExport.encoder.encode(document)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("phoneStatus"))
        #expect(!text.contains("bluetoothIconSeenAfter"))
        #expect(try CaptureExport.decoder.decode(CaptureExport.Document.self, from: data) == document)
    }
}
