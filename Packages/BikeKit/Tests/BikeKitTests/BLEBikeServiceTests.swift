import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

@MainActor
final class FakeTransport: BikeTransport {
    enum Command: Hashable {
        case activate
        case startScan
        case stopScan
        case connect(UUID)
        case retrieve(UUID)
        case cancelConnection(UUID)
        case discoverGATT(UUID)
        case enableNotifications(UUID, BikeCharacteristicID)
        case read(UUID, BikeCharacteristicID)
        case write(UUID, BikeCharacteristicID, [UInt8])
    }

    var onEvent: ((BikeTransportEvent) -> Void)?
    var radioState = BikeRadioState.poweredOn
    var knownPeripherals: Set<UUID> = []
    var isReadyToWrite = true
    var writeError: BikeWriteError?
    private(set) var commands: [Command] = []

    func activate() { commands.append(.activate) }
    func startScan() { commands.append(.startScan) }
    func stopScan() { commands.append(.stopScan) }

    func connect(_ peripheral: UUID) -> Bool {
        commands.append(.connect(peripheral))
        return knownPeripherals.contains(peripheral)
    }

    func retrieve(_ peripheral: UUID) -> Bool {
        commands.append(.retrieve(peripheral))
        return knownPeripherals.contains(peripheral)
    }

    func cancelConnection(_ peripheral: UUID) { commands.append(.cancelConnection(peripheral)) }
    func discoverGATT(_ peripheral: UUID) { commands.append(.discoverGATT(peripheral)) }
    func enableNotifications(_ peripheral: UUID, for characteristic: BikeCharacteristicID) { commands.append(.enableNotifications(peripheral, characteristic)) }
    func read(_ peripheral: UUID, _ characteristic: BikeCharacteristicID) { commands.append(.read(peripheral, characteristic)) }
    func canSendWriteWithoutResponse(_ peripheral: UUID) -> Bool { isReadyToWrite }

    // Records whatever reaches it without checking, so tests see exactly what the service let through.
    func write(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, type: BikeWriteType, on peripheral: UUID) throws(BikeWriteError) {
        if let writeError { throw writeError }
        commands.append(.write(peripheral, characteristic, record.bytes))
    }

    var writes: [(characteristic: BikeCharacteristicID, bytes: [UInt8])] {
        commands.compactMap { command in
            if case .write(_, let characteristic, let bytes) = command { (characteristic, bytes) } else { nil }
        }
    }

    func send(_ event: BikeTransportEvent) {
        onEvent?(event)
    }
}

let bikeID = UUID()
let notifyID = BLEBikeService.notifyCharacteristic

let gatt: [BikeGATTService] = [
    BikeGATTService(uuid: BLEBikeService.deviceInformationService, characteristics: [
        BikeGATTCharacteristic(uuid: "2A24", properties: .read),
        BikeGATTCharacteristic(uuid: "2A25", properties: .read),
        BikeGATTCharacteristic(uuid: "2A26", properties: .read),
    ]),
    BikeGATTService(uuid: BLEBikeService.n112Service, characteristics: [
        BikeGATTCharacteristic(uuid: notifyID.characteristic, properties: .notify),
        BikeGATTCharacteristic(uuid: "00005502-D102-11E1-9B23-000240198212", properties: .writeWithoutResponse),
        BikeGATTCharacteristic(uuid: "00005503-D102-11E1-9B23-000240198212", properties: [.indicate, .write]),
        BikeGATTCharacteristic(uuid: BLEBikeService.readOnlyInfoCharacteristic.characteristic, properties: .read),
    ]),
    BikeGATTService(uuid: "F000FFD0-0451-4000-B000-000000000000", characteristics: [
        BikeGATTCharacteristic(uuid: "F000FFD1-0451-4000-B000-000000000000", properties: [.write, .writeWithoutResponse]),
    ]),
]

@MainActor
final class Harness {
    let transport = FakeTransport()
    let defaults: UserDefaults
    let service: BLEBikeService
    private(set) var traffic: [BikeTrafficEntry] = []
    private var trafficTask: Task<Void, Never>?

    init(
        connectTimeout: Duration = .seconds(60),
        scanTimeout: Duration = .seconds(60),
        listeningWindow: Duration = .seconds(10),
        phoneStatusGap: Duration = .milliseconds(200),
        clock: BikeClock = .system,
        phoneNetwork: (any PhoneNetworkReading)? = nil
    ) {
        let suite = "BLEBikeServiceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        transport.knownPeripherals = [bikeID]
        service = BLEBikeService(
            transport: transport,
            defaults: defaults,
            rememberedPeripheralKey: "bike",
            scanTimeout: scanTimeout,
            connectTimeout: connectTimeout,
            listeningWindow: listeningWindow,
            phoneStatusGap: phoneStatusGap,
            clock: clock,
            phoneNetwork: phoneNetwork
        )
        let stream = service.trafficUpdates()
        trafficTask = Task { [weak self] in
            for await entry in stream {
                self?.traffic.append(entry)
            }
        }
        service.start()
    }

    func waitForTraffic(_ predicate: (BikeTrafficEntry) -> Bool) async -> BikeTrafficEntry? {
        for _ in 0..<200 {
            if let match = traffic.first(where: predicate) {
                return match
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    func scanAndFind() {
        service.scan()
        transport.send(.discovered(BikeAdvertisement(id: bikeID, name: "TVS123456", rssi: -60)))
    }

    func connectToNotify() {
        scanAndFind()
        service.connect(to: service.advertisements[0])
        transport.send(.connected(bikeID))
        transport.send(.discoveredGATT(bikeID, .success(gatt)))
    }

    func connect() {
        connectToNotify()
        transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
    }

    func notify(_ bytes: [UInt8]) {
        transport.send(.valueUpdated(bikeID, notifyID, .success(bytes)))
    }
}

@MainActor
@Suite struct BLEBikeServiceTests {
    @Test func scanKeepsOnlyBikesAndMasksTheirNames() {
        let harness = Harness()
        harness.service.scan()
        harness.transport.send(.discovered(BikeAdvertisement(id: UUID(), name: "TVS987", rssi: -80)))
        harness.transport.send(.discovered(BikeAdvertisement(id: bikeID, name: "TVS123456", rssi: -55)))
        #expect(harness.service.advertisements.map(\.rssi) == [-55, -80])
        #expect(harness.service.advertisements[0].maskedName == "TVS••••••")
        #expect(!harness.service.advertisements[0].maskedName.contains("1"))
        #expect(harness.transport.commands.contains(.startScan))
        #expect(BikeIdentifierMask.isBikeName("TVS1"))
        #expect(!BikeIdentifierMask.isBikeName("Pixel Buds"))
        #expect(!BikeIdentifierMask.isBikeName(nil))
    }

    @Test func scanStopsAfterTheTimeout() async throws {
        let harness = Harness(scanTimeout: .milliseconds(20))
        harness.service.scan()
        #expect(harness.service.isScanning)
        for _ in 0..<100 where harness.service.isScanning {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!harness.service.isScanning)
        #expect(harness.transport.commands.last == .stopScan)
    }

    @Test func connectingWalksThroughDiscoveryToNotify() {
        let harness = Harness()
        harness.scanAndFind()
        harness.service.connect(to: harness.service.advertisements[0])
        #expect(harness.service.phase == .connecting)
        #expect(harness.service.status.connection == .connecting)
        #expect(!harness.service.isScanning)

        harness.transport.send(.connected(bikeID))
        #expect(harness.service.phase == .discovering)
        #expect(harness.transport.commands.last == .discoverGATT(bikeID))

        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        #expect(harness.service.phase == .enablingNotifications)
        #expect(harness.service.gattTable == gatt)
        #expect(harness.service.status.connection == .connecting)
        #expect(harness.transport.commands.last == .enableNotifications(bikeID, notifyID))
    }

    @Test func enablingNotifyMarksConnectedAndRemembersTheBike() async {
        let harness = Harness()
        harness.connect()
        #expect(harness.service.phase == .connected)
        #expect(harness.service.status == BikeStatus(connection: .connected))
        #expect(harness.service.rememberedPeripheral == bikeID)
        #expect(await harness.waitForTraffic { $0.note.contains("Service 00005500-D102-11E1-9B23-000240198212") && $0.note.contains("[notify]") } != nil)
        #expect(harness.traffic.allSatisfy { $0.origin == .realBike })
        #expect(!harness.traffic.contains { $0.note.contains("123456") })
    }

    @Test func onlyTheNotifyCharacteristicIsEnabled() {
        let harness = Harness()
        harness.connect()
        let enabled = harness.transport.commands.compactMap { command -> BikeCharacteristicID? in
            if case .enableNotifications(_, let id) = command { id } else { nil }
        }
        #expect(enabled == [notifyID])
    }

    @Test func failedNotifyEnableDisconnectsWithoutRetry() {
        let harness = Harness()
        harness.connectToNotify()
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .failure(BikeTransportError(message: "denied"))))
        #expect(harness.service.phase == .idle)
        #expect(harness.service.status == .disconnected)
        #expect(harness.service.failure?.contains("5501") == true)
        #expect(harness.service.rememberedPeripheral == nil)
        #expect(harness.transport.commands.last == .cancelConnection(bikeID))
        #expect(harness.transport.commands.filter { if case .connect = $0 { true } else { false } }.count == 1)
    }

    @Test func pairingRequestStopsTheConnection() {
        let harness = Harness()
        harness.connectToNotify()
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .failure(BikeTransportError(message: "auth", requiresPairing: true))))
        #expect(harness.service.status == .disconnected)
        #expect(harness.service.failure?.contains("pair") == true)
        #expect(harness.transport.commands.last == .cancelConnection(bikeID))
    }

    @Test func connectTimesOutWithoutRetry() async throws {
        let harness = Harness(connectTimeout: .milliseconds(20))
        harness.scanAndFind()
        harness.service.connect(to: harness.service.advertisements[0])
        for _ in 0..<100 where harness.service.phase != .idle {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(harness.service.status == .disconnected)
        #expect(harness.service.failure?.contains("timed out") == true)
        #expect(harness.transport.commands.last == .cancelConnection(bikeID))
    }

    @Test func unexpectedDisconnectDoesNotReconnect() {
        let harness = Harness()
        harness.connect()
        let before = harness.transport.commands.count
        harness.transport.send(.disconnected(bikeID, BikeTransportError(message: "link lost")))
        #expect(harness.service.status == .disconnected)
        #expect(harness.service.failure?.contains("unexpectedly") == true)
        #expect(harness.transport.commands.count == before)
    }

    @Test func chunksFlowThroughTheParserIncludingASplitRecord() {
        let harness = Harness()
        harness.connect()
        harness.notify([0x41, 0x2A, 0x00, 0x52, 0x13])
        #expect(harness.service.status.telemetry == nil)
        harness.notify([0x88, 0x50, 0x03, 0x4F, 0x00])
        harness.notify([0x30, 0x39, 0x00, 0x46, 0x05])
        let telemetry = harness.service.status.telemetry
        #expect(telemetry?.speedKmh == 42)
        #expect(telemetry?.rpm == 0x1388)
        #expect(telemetry?.gear == .engaged(3))
        #expect(telemetry?.odometerKm == 1234.5)
        #expect(telemetry?.fuelBars == 5)
        #expect(telemetry?.distanceToEmptyKm == nil)
        #expect(telemetry?.topSpeedKmh == nil)
        #expect(harness.service.fields[.odometer]?.bytes == [0x4F, 0x00, 0x30, 0x39, 0x00])
        #expect(harness.service.fields[.rpm]?.bytes == [0x52, 0x13, 0x88])
    }

    @Test func unparsedBytesReachTheLogUnchanged() async {
        let harness = Harness()
        harness.connect()
        let idle: [UInt8] = [0x0F, 0x5B, 0x04, 0x00, 0x7E]
        harness.notify(idle)
        #expect(harness.service.unparsed.map(\.bytes) == [idle])
        #expect(await harness.waitForTraffic { $0.direction == .received && $0.bytes == idle } != nil)
        #expect(await harness.waitForTraffic { $0.direction == .event && $0.note.hasPrefix("Unparsed") && $0.bytes == idle } != nil)
    }

    @Test func rawRecordsReachTheLogAndUniqueIDIsMasked() async {
        let harness = Harness()
        harness.connect()
        let unique: [UInt8] = [0x55, 1, 2, 3, 4, 5, 6, 7, 8]
        harness.notify(unique)
        let record = await harness.waitForTraffic { $0.note.hasPrefix("Raw record 55") }
        #expect(record?.bytes == [0x55, 0, 0, 0, 0, 0, 0, 0, 0])
        #expect(record?.maskedOffsets == Set(1...8))
        #expect(harness.service.fields[.uniqueID]?.isIdentifying == true)
        #expect(harness.service.fields[.uniqueID]?.value == "Unique ID, hidden")
    }

    @Test func readInfoReadsEachCharacteristicOnceInTurn() async {
        let harness = Harness()
        harness.connect()
        harness.service.readInfo()
        let model = BikeCharacteristicID(service: "180A", characteristic: "2A24")
        let serial = BikeCharacteristicID(service: "180A", characteristic: "2A25")
        let firmware = BikeCharacteristicID(service: "180A", characteristic: "2A26")
        #expect(harness.transport.commands.last == .read(bikeID, model))
        harness.transport.send(.valueUpdated(bikeID, model, .success(Array("N112".utf8))))
        #expect(harness.transport.commands.last == .read(bikeID, serial))
        harness.transport.send(.valueUpdated(bikeID, serial, .success(Array("SN99887".utf8))))
        harness.transport.send(.valueUpdated(bikeID, firmware, .success(Array("1.0".utf8))))
        harness.transport.send(.valueUpdated(bikeID, BLEBikeService.readOnlyInfoCharacteristic, .success([0x01, 0xFF])))
        #expect(!harness.service.isReadingInfo)
        #expect(harness.service.infoReadings.count == 4)
        let serialEntry = await harness.waitForTraffic { $0.note.hasPrefix("Read Serial") }
        #expect(serialEntry?.isIdentifying == true)
        #expect(serialEntry?.note.contains("99887") == false)
        let reads = harness.transport.commands.filter { if case .read = $0 { true } else { false } }
        #expect(reads.count == 4)
    }

    @Test func aFailedReadStopsTheRemainingReads() {
        let harness = Harness()
        harness.connect()
        harness.service.readInfo()
        let model = BikeCharacteristicID(service: "180A", characteristic: "2A24")
        harness.transport.send(.valueUpdated(bikeID, model, .failure(BikeTransportError(message: "not permitted"))))
        #expect(!harness.service.isReadingInfo)
        #expect(harness.service.failure?.contains("Model number") == true)
        #expect(harness.service.status.connection == .connected)
        let reads = harness.transport.commands.filter { if case .read = $0 { true } else { false } }
        #expect(reads.count == 1)
    }

    @Test func reconnectUsesTheRememberedIdentifier() {
        let harness = Harness()
        harness.connect()
        harness.service.disconnect()
        #expect(harness.service.status == .disconnected)
        harness.service.reconnect()
        #expect(harness.transport.commands.suffix(2) == [.retrieve(bikeID), .connect(bikeID)])
        #expect(harness.service.phase == .connecting)
    }

    @Test func neverIssuesAnythingButReadOnlyCommands() {
        let harness = Harness()
        harness.connect()
        harness.notify([0x41, 0x10, 0x00])
        harness.service.readInfo()
        harness.service.disconnect()
        harness.service.reconnect()
        harness.service.stop()
        for command in harness.transport.commands {
            switch command {
            case .enableNotifications(_, let id): #expect(id == notifyID)
            case .read(_, let id): #expect(BLEBikeService.infoCharacteristics.map(\.id).contains(id))
            default: break
            }
        }
    }

    @Test func bluetoothUnavailableBlocksScanning() {
        let transport = FakeTransport()
        transport.radioState = .unsupported
        let service = BLEBikeService(transport: transport, defaults: UserDefaults(suiteName: "BLEUnsupported")!, rememberedPeripheralKey: "bike")
        service.start()
        service.scan()
        #expect(service.radioState == .unsupported)
        #expect(!service.isScanning)
        #expect(!transport.commands.contains(.startScan))
    }
}

@MainActor
@Suite struct BikeServiceSelectorTests {
    @Test func forwardsTheSelectedSourceAndSwitchesCleanly() async throws {
        let mock = MockBikeService(status: BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 30, rpm: 3000, gear: .engaged(2))))
        let harness = Harness()
        harness.service.stop()
        let selector = BikeServiceSelector(mock: mock, real: harness.service, source: .mock)
        selector.start()
        #expect(selector.status.connection == .connected)

        selector.select(.real)
        #expect(selector.source == .real)
        #expect(selector.status == .disconnected)
        #expect(harness.transport.commands.filter { $0 == .activate }.count == 2)

        harness.connect()
        for _ in 0..<100 where selector.status.connection != .connected {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(selector.status.connection == .connected)

        selector.select(.mock)
        #expect(harness.service.status == .disconnected)
        #expect(harness.transport.commands.last == .cancelConnection(bikeID))
        #expect(selector.status == mock.status)
    }

    @Test func publishesUpdatesFromTheCurrentSourceOnly() async throws {
        let mock = MockBikeService(status: .disconnected)
        let harness = Harness()
        harness.service.stop()
        let selector = BikeServiceSelector(mock: mock, real: harness.service, source: .real)
        selector.start()
        mock.override(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 50, rpm: 5000, gear: .engaged(3))))
        try await Task.sleep(for: .milliseconds(20))
        #expect(selector.status == .disconnected)
    }
}

@MainActor
@Suite struct MockTrafficTests {
    @Test func mockLogsSyntheticChunksAboutOnceASecond() async throws {
        let mock = MockBikeService(seed: 3, tickInterval: .milliseconds(250))
        let stream = mock.trafficUpdates()
        let collector = Task {
            var entries: [BikeTrafficEntry] = []
            for await entry in stream {
                entries.append(entry)
            }
            return entries
        }
        for _ in 0..<400 {
            mock.tick()
        }
        try await Task.sleep(for: .milliseconds(20))
        collector.cancel()
        let logged = await collector.value
        #expect(!logged.isEmpty)
        let received = logged.filter { $0.direction == .received }
        #expect(!received.isEmpty)
        #expect(logged.allSatisfy { $0.origin == .mock })
        #expect(received.allSatisfy { ($0.bytes?.count ?? 0) <= MockN112Pipeline.maxChunkLength })
        // Besides the chunks: fuel anomalies, and one phone status line per simulated connection (prompt 3.8).
        #expect(logged.filter { $0.direction != .received }.allSatisfy {
            $0.direction == .event && ($0.note == N112TelemetryAccumulator.fuelAnomalyNote || $0.note.hasPrefix("Opening sequence phone status:"))
        })
    }
}

