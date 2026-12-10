import BikeKit
import BikeProtocol
import Foundation
import Testing
@testable import Kestrel

@MainActor
@Suite struct LastKnownBikeStoreTests {
    private func makeStore() -> (LastKnownBikeStore, UserDefaults) {
        let suite = "LastKnownBikeStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (LastKnownBikeStore(defaults: defaults, key: "lastKnown"), defaults)
    }

    @Test func keepsTheLatestValuesAndReportsTheirAge() {
        let (store, _) = makeStore()
        let start = Date(timeIntervalSince1970: 1_000_000)
        let telemetry = BikeTelemetry(speedKmh: 40, rpm: 4000, gear: .engaged(3), odometerKm: 1234.5, fuelBars: 6, distanceToEmptyKm: 180)
        store.record(BikeStatus(connection: .connected, telemetry: telemetry), from: .real, at: start)

        let later = BikeTelemetry(speedKmh: 0, rpm: 1400, gear: .neutral, odometerKm: 1240, topSpeedKmh: 92)
        store.record(BikeStatus(connection: .connected, telemetry: later), from: .real, at: start.addingTimeInterval(10))

        let value = store.value(for: .real)
        #expect(value?.odometerKm == 1240)
        #expect(value?.fuelBars == 6)
        #expect(value?.topSpeedKmh == 92)
        #expect(value?.averageSpeedKmh == nil)
        #expect(value?.age(at: start.addingTimeInterval(3_610)) == 3_600)
        #expect(store.value(for: .mock) == nil)
    }

    @Test func persistsOnDisconnectAndReloads() {
        let (store, defaults) = makeStore()
        let start = Date(timeIntervalSince1970: 2_000_000)
        store.record(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 0, gear: .neutral, fuelBars: 3)), from: .mock, at: start)
        store.record(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 0, gear: .neutral, fuelBars: 2)), from: .mock, at: start.addingTimeInterval(5))
        #expect(LastKnownBikeStore(defaults: defaults, key: "lastKnown").value(for: .mock)?.fuelBars == 3)

        store.record(.disconnected, from: .mock, at: start.addingTimeInterval(6))
        let reloaded = LastKnownBikeStore(defaults: defaults, key: "lastKnown").value(for: .mock)
        #expect(reloaded?.fuelBars == 2)
        #expect(reloaded?.seenAt == start.addingTimeInterval(5))
    }

    @Test func keepsTheOdometerTenthAndShowsOneDecimal() throws {
        let (store, defaults) = makeStore()
        let odometer = Double(98_765) / N112Odometer.rawUnitsPerKilometre
        store.record(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 0, gear: nil, odometerKm: odometer)), from: .real)
        store.record(.disconnected, from: .real)
        let reloaded = try #require(LastKnownBikeStore(defaults: defaults, key: "lastKnown").value(for: .real)?.odometerKm)
        #expect(reloaded == 9_876.5)
        let decimal = Locale.current.decimalSeparator ?? "."
        #expect(BikeStatusBox.odometerText(reloaded).hasSuffix("\(decimal)5"))
        #expect(BikeStatusBox.odometerText(reloaded) == 9_876.5.formatted(.number.precision(.fractionLength(1))))
        #expect(BikeStatusBox.odometerText(nil) == "—")
    }

    @Test func dropsTheStoredRangeFromEarlierVersions() throws {
        let (_, defaults) = makeStore()
        let old = #"{"real":{"odometerKm":1234.5,"fuelBars":4,"distanceToEmptyKm":120,"seenAt":0}}"#
        defaults.set(Data(old.utf8), forKey: "lastKnown")
        let value = try #require(LastKnownBikeStore(defaults: defaults, key: "lastKnown").value(for: .real))
        #expect(value.fuelBars == 4)
        #expect(value.odometerKm == 1234.5)
    }

    @Test func decodesValuesStoredBeforeTheFuelReadTimeExisted() throws {
        let (_, defaults) = makeStore()
        let old = #"{"real":{"odometerKm":1234.5,"fuelBars":4,"topSpeedKmh":100,"averageSpeedKmh":30,"seenAt":0}}"#
        defaults.set(Data(old.utf8), forKey: "lastKnown")
        let value = try #require(LastKnownBikeStore(defaults: defaults, key: "lastKnown").value(for: .real))
        #expect(value.fuelBars == 4)
        #expect(value.fuelReadAt == nil)
        #expect(value.seenAt == Date(timeIntervalSinceReferenceDate: 0))
    }

    @Test func keepsTheFuelReadTimeWithItsBarsAndPersistsIt() {
        let (store, defaults) = makeStore()
        let start = Date(timeIntervalSince1970: 3_000_000)
        let readAt = start.addingTimeInterval(-1)
        store.record(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 1400, gear: nil, fuelBars: 5, fuelReadAt: readAt)), from: .real, at: start)
        store.record(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 20, rpm: 3000, gear: nil, odometerKm: 100)), from: .real, at: start.addingTimeInterval(60))
        #expect(store.value(for: .real)?.fuelReadAt == readAt)
        #expect(store.value(for: .real)?.seenAt == start.addingTimeInterval(60))

        let nextConnection = start.addingTimeInterval(3_600)
        store.record(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 1400, gear: nil, fuelBars: 4, fuelReadAt: nextConnection)), from: .real, at: nextConnection)
        store.record(.disconnected, from: .real, at: nextConnection.addingTimeInterval(5))
        let reloaded = LastKnownBikeStore(defaults: defaults, key: "lastKnown").value(for: .real)
        #expect(reloaded?.fuelBars == 4)
        #expect(reloaded?.fuelReadAt == nextConnection)
    }

    @Test func ignoresTelemetryWithNoClusterValues() {
        let (store, _) = makeStore()
        store.record(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 30, rpm: 3000, gear: .engaged(2))), from: .real)
        #expect(store.value(for: .real) == nil)
    }
}

@MainActor
@Suite struct RealTrafficCaptureTests {
    @Test func rawEntriesKeepTheirBytesAndOrigin() {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        let idle: [UInt8] = [0x0F, 0x5B, 0x04]
        capture.record(BikeTrafficEntry(direction: .received, bytes: idle, note: "5501 notification, 3 bytes", origin: .realBike))
        let entry = capture.allEntries.last
        #expect(entry?.bytes == idle)
        #expect(entry?.packet == nil)
        #expect(entry?.origin == .realBike)
        #expect(entry?.isSynthetic == false)
    }

    @Test func maskedEntriesExportWithXXForTheUniqueIDBytes() {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        let masked: [UInt8] = [0x57, 0xF0, 0x55, 0, 0, 0, 0, 0, 0, 0, 0]
        capture.record(BikeTrafficEntry(direction: .received, bytes: masked, note: "5501 notification", origin: .realBike, maskedOffsets: Set(3...10)))
        #expect(capture.allEntries.last?.maskedOffsets == Set(3...10))
        for redacts in [true, false] {
            let entry = CaptureExport(entries: capture.allEntries, redactsIdentifiers: redacts).document.entries.last
            #expect(entry?.hex == "57 F0 55 XX XX XX XX XX XX XX XX")
            #expect(entry?.redacted == false)
        }
    }

    @Test func exportMarksRealEntriesAndRedactsIdentifiers() throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        capture.send([NavigationMessage(pictogramID: 7).packet], note: "Manual")
        capture.record(BikeTrafficEntry(direction: .received, bytes: [0x0F, 0x5B, 0x04], note: "Idle", origin: .realBike))
        capture.record(BikeTrafficEntry(direction: .received, bytes: Array("SN12345".utf8), note: "Read Serial number", origin: .realBike, isIdentifying: true))

        let redacted = CaptureExport(entries: capture.allEntries).document
        #expect(!redacted.synthetic)
        #expect(redacted.containsRealBikeData)
        #expect(redacted.identifiersRedacted)
        #expect(redacted.entries.map(\.synthetic) == [true, false, false])
        #expect(redacted.entries.map(\.source) == [.mock, .realBike, .realBike])
        #expect(redacted.entries[1].hex == "0F 5B 04")
        #expect(redacted.entries[2].hex == nil)
        #expect(redacted.entries[2].redacted)
        #expect(redacted.entries[2].byteCount == 7)
        #expect(CaptureExport(entries: capture.allEntries).fileName.contains("real bike"))

        let full = CaptureExport(entries: capture.allEntries, redactsIdentifiers: false).document
        #expect(full.entries[2].hex == Packet.hex(Array("SN12345".utf8)))

        let data = try CaptureExport(entries: capture.allEntries).data()
        #expect(!String(decoding: data, as: UTF8.self).contains(Packet.hex(Array("SN12345".utf8))))
    }

    @Test func mockOnlyExportStaysSynthetic() {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        capture.record(BikeTrafficEntry(direction: .received, bytes: [0x41, 0x10, 0x00], note: "Synthetic", origin: .mock))
        let document = CaptureExport(entries: capture.allEntries).document
        #expect(document.synthetic)
        #expect(!document.containsRealBikeData)
    }

    @Test func mockToolsAreOffWhileTheRealBikeIsSelected() {
        let mock = MockBikeService(status: .disconnected)
        let capture = PacketCapture(source: mock, mock: mock, isMockActive: { false })
        capture.send([NavigationMessage(pictogramID: 1).packet], note: "Manual")
        capture.overrideBike(with: TelemetryMessage(speedKmh: 50, rpm: 5000, gear: 3))
        capture.run(.arrowSweep, hold: .zero)
        #expect(capture.allEntries.isEmpty)
        #expect(mock.status == .disconnected)
        #expect(capture.testRun == nil)
    }
}
