import BikeKit
import Foundation
import SwiftData
import Testing
@testable import Kestrel

@MainActor
private final class ScriptedTransport: BikeTransport {
    var onEvent: ((BikeTransportEvent) -> Void)?
    var radioState = BikeRadioState.poweredOn
    private(set) var connects = 0
    private(set) var writes: [[UInt8]] = []

    func activate() {}
    func startScan() {}
    func stopScan() {}
    func connect(_ peripheral: UUID) -> Bool {
        connects += 1
        return true
    }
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

private final class CountingLocationProvider: LocationProvider {
    private(set) var parkingLookups = 0

    func requestAuthorization() {}
    func setUpdating(_ isUpdating: Bool) {}
    func locationUpdates() -> AsyncStream<LocationFix> { AsyncStream { $0.finish() } }

    func currentLocation() async -> LocationFix? {
        parkingLookups += 1
        return LocationFix(timestamp: .now, latitude: 18.5, longitude: 73.8, horizontalAccuracy: 5)
    }
}

private final class NamelessGeocoder: PlaceGeocoder {
    func placeName(latitude: Double, longitude: Double) async -> String? { nil }
}

@MainActor
private final class SkippedTime {
    var seconds: TimeInterval = 0
}

// The opening sequence's short waits and the reconnect delay pass at once, moving the clock on by their
// length; the stream health check (1 s) and the notify timeout (20 s) never end during a test.
@MainActor
private func quickClock() -> BikeClock {
    let skipped = SkippedTime()
    return BikeClock(now: { Date.now.addingTimeInterval(skipped.seconds) }, sleep: { duration in
        guard duration < .seconds(1) || (duration > .seconds(1) && duration <= BikeConnectionManager.minimumReconnectDelay) else {
            try await Task.sleep(for: .seconds(3_600))
            return
        }
        let parts = duration.components
        skipped.seconds += TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    })
}

private let bike = UUID()
private let gatt = [
    BikeGATTService(uuid: BLEBikeService.n112Service, characteristics: [
        BikeGATTCharacteristic(uuid: BLEBikeService.notifyCharacteristic.characteristic, properties: .notify),
        BikeGATTCharacteristic(uuid: BikeWritePolicy.characteristic.characteristic, properties: .writeWithoutResponse),
    ]),
]

@MainActor
private func settle() async {
    for _ in 0..<200 {
        await Task.yield()
    }
}

@MainActor
@Suite struct ConnectionManagerConsumerTests {
    @Test func theParkedSpotIsSavedOncePerIgnitionCycleNotPerReconnectAttempt() async throws {
        let defaults = UserDefaults(suiteName: "ConnectionManagerConsumerTests.\(UUID().uuidString)")!
        defaults.set(bike.uuidString, forKey: "bike")
        defaults.set(true, forKey: BikeConnectionSettings.standard.pairedKey)
        let transport = ScriptedTransport()
        let clock = quickClock()
        let real = BLEBikeService(transport: transport, defaults: defaults, rememberedPeripheralKey: "bike", clock: clock)
        let selector = KestrelBikeService(mock: MockBikeService(status: .disconnected), real: real, source: .real)
        selector.start()
        let manager = BikeConnectionManager(service: real, source: .real, defaults: defaults, clock: clock)
        manager.start()

        let location = CountingLocationProvider()
        let parked = ParkedLocationService(
            bikeService: selector,
            locationProvider: location,
            geocoder: NamelessGeocoder(),
            modelContext: ModelContext(try ModelContainer.kestrelInMemory())
        )
        let parking = Task { await parked.run() }
        await settle()

        for cycle in 1...2 {
            #expect(transport.connects == cycle)
            transport.onEvent?(.connected(bike))
            transport.onEvent?(.discoveredGATT(bike, .success(gatt)))
            transport.onEvent?(.notifyStateChanged(bike, BLEBikeService.notifyCharacteristic, .success(true)))
            await settle()
            transport.onEvent?(.valueUpdated(bike, BLEBikeService.notifyCharacteristic, .success([0x4F, 0x00, 0x10, 0x00, 0x00, 0x46, 0x05])))
            await settle()
            #expect(manager.state == .live)
            #expect(selector.status.connection == .connected)
            transport.onEvent?(.disconnected(bike, BikeTransportError(message: "CBErrorDomain 6", isConnectionTimeout: true, cbErrorCode: 6)))
            await settle()
            #expect(selector.status.connection == .disconnected)
            #expect(location.parkingLookups == cycle)
        }
        #expect(transport.writes.allSatisfy { $0.first != 0x4D })
        parking.cancel()
        selector.stop()
    }
}

@Suite struct BikeConnectionTextTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var parked: LastKnownBike {
        LastKnownBike(odometerKm: 7_725.6, fuelBars: 8, topSpeedKmh: 88, averageSpeedKmh: 9, seenAt: now.addingTimeInterval(-7_200))
    }

    private func elapsed(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 1))
    }

    private func home(_ state: BikeConnectionManagerState?, status: BikeStatus = .disconnected, stalled: Bool = false) -> BikeConnectionText.Home {
        BikeConnectionText.home(state, status: status, lastKnown: parked, isStalled: stalled, now: now)
    }

    @Test func demoDataKeepsTodaysWording() {
        let live = BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 0, gear: nil))
        #expect(home(.demoData, status: live) == .init(title: "Connected", detail: "Live", isActive: true))
        #expect(home(nil, status: .disconnected) == .init(title: "Disconnected", detail: "Seen \(elapsed(7_200)) ago", isActive: false))
        #expect(home(.demoData, status: BikeStatus(connection: .connected)) == .init(title: "Connected", detail: "Waiting for data", isActive: true))
    }

    @Test func everyManagerStateHasPlainText() {
        #expect(home(.unpaired).detail == "Pair your bike in Settings")
        #expect(home(.waitingForBike).title == "Waiting for the bike")
        #expect(home(.discovering).title == "Connecting")
        #expect(home(.startingStream) == .init(title: "Connected", detail: "Waiting for data", isActive: true))
        #expect(home(.connectedNoData).detail == "No data from the bike")
        #expect(home(.live).detail == "Live")
        #expect(home(.live, stalled: true).detail == "No data for a moment")
        #expect(home(.bikeOff(since: now.addingTimeInterval(-720), cause: "", isIgnitionOff: true)) == .init(title: "Bike is off", detail: "\(elapsed(720)) ago", isActive: false))
        #expect(home(.bikeOff(since: now.addingTimeInterval(-20), cause: "", isIgnitionOff: true)).detail == "Just now")
        #expect(home(.bikeOff(since: now, cause: "CBError 7, the bike ended the connection", isIgnitionOff: false)).title == "Disconnected")
        #expect(home(.bluetoothOff).title == "Bluetooth is off")
        #expect(home(.bluetoothUnauthorized).title == "Bluetooth not allowed")
        #expect(home(.failed(reason: "Discovery failed", step: .discovery)) == .init(title: "Connection stopped", detail: "Retry in Settings", isActive: false))
        #expect(home(.pausedByOwner).title == "Paused")
    }

    @Test func ignitionOffIsNotWordedAsAnError() {
        let settings = BikeConnectionText.settings(.bikeOff(since: now, cause: "CBError 6, timed out (the bike went silent or ignition was turned off)", isIgnitionOff: true), isStalled: false)
        #expect(settings.status == "Bike off")
        #expect(settings.note?.contains("CBError") == false)
        let failed = BikeConnectionText.settings(.failed(reason: "Notify on 5501 was not confirmed within 20 sec.", step: .notify), isStalled: false, showsDetails: true)
        #expect(failed.status == "Stopped")
        #expect(failed.note == "Kestrel could not finish connecting to the bike and does not try again until you press Retry. Details: Enabling notify on 5501: Notify on 5501 was not confirmed within 20 sec.")
    }

    @Test func connectedUsesLastKnownValuesUntilLiveOnesArrive() {
        let partial = BikeTelemetry(speedKmh: 0, rpm: 1_750, gear: nil, odometerKm: 7_726.1)
        let values = BikeStatusBox.Values(partial, standingIn: parked)
        #expect(values.odometerKm == 7_726.1)
        #expect(values.fuel.bars == 8)
        #expect(values.fuel.source == .lastKnown)
        #expect(values.topSpeedKmh == 88)
        let empty = BikeStatusBox.Values(nil, standingIn: parked)
        #expect(empty.odometerKm == 7_725.6)
    }
}

@Suite struct ConnectionManagerExportTests {
    @Test func exportCarriesStatesAndTimingsWithoutIdentifiers() async throws {
        let id = UUID()
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let document = await MainActor.run {
            let defaults = UserDefaults(suiteName: "ConnectionManagerExportTests.\(UUID().uuidString)")!
            defaults.set(id.uuidString, forKey: "bike")
            defaults.set(true, forKey: BikeConnectionSettings.standard.pairedKey)
            let transport = ScriptedTransport()
            let clock = quickClock()
            let real = BLEBikeService(transport: transport, defaults: defaults, rememberedPeripheralKey: "bike", clock: clock)
            real.start()
            let manager = BikeConnectionManager(service: real, source: .real, defaults: defaults, clock: clock)
            manager.start()
            transport.onEvent?(.connected(id))
            transport.onEvent?(.discoveredGATT(id, .success(gatt)))
            transport.onEvent?(.notifyStateChanged(id, BLEBikeService.notifyCharacteristic, .success(true)))
            return CaptureExport(entries: [], exportedAt: start, source: .real, connectionHistory: manager.history, connectionTimings: manager.timings).document
        }
        let section = try #require(document.connectionManager)
        #expect(section.minimumReconnectDelaySeconds == 5)
        #expect(section.noDataTimeoutSeconds == 5)
        #expect(section.notifyTimeoutSeconds == 20)
        #expect(section.states.map(\.state).contains("waiting for the bike"))
        #expect(section.states.map(\.state).contains("starting the stream"))
        let connection = try #require(section.connections.first)
        #expect(connection.kind == .automatic)
        #expect(connection.linkedAt != nil)
        #expect(connection.secondsDiscoveryToNotify != nil)
        let json = String(decoding: try CaptureExport(entries: [], connectionHistory: [], connectionTimings: []).data(), as: UTF8.self)
        #expect(!json.contains("connectionManager"))
        let full = try CaptureExport.encoder.encode(document)
        #expect(!String(decoding: full, as: UTF8.self).contains(id.uuidString))
        let decoded = try CaptureExport.decoder.decode(CaptureExport.Document.self, from: full)
        #expect(decoded.connectionManager?.states.map(\.state) == section.states.map(\.state))
        #expect(decoded.connectionManager?.connections.count == section.connections.count)
    }
}
