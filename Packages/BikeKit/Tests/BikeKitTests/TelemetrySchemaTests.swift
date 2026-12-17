import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

private let speedAndRPM: [UInt8] = [0x41, 0x07, 0x00, 0x52, 0x06, 0xD6]
private let snapshot: [UInt8] = [0x54, 0x00, 0x4F, 0x00, 0x30, 0x39, 0x00, 0x46, 0x06, 0x49, 0x64, 0x00]
private let syntheticUniqueID: [UInt8] = [0x55, 0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6, 0x17, 0x28]
private let identifyingBytes = Array(syntheticUniqueID.dropFirst())

private let readTime = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func accumulate(_ chunks: [[UInt8]]) -> BikeTelemetry? {
    accumulate(chunks.enumerated().map { (readTime.addingTimeInterval(Double($0.offset)), $0.element) })
}

private func accumulate(_ timedChunks: [(Date, [UInt8])]) -> BikeTelemetry? {
    var parser = N112StreamParser()
    var accumulator = N112TelemetryAccumulator()
    for (date, chunk) in timedChunks {
        for event in parser.consume(chunk) {
            accumulator.apply(event, at: date)
        }
    }
    return accumulator.telemetry
}

private func containsIdentifyingBytes(_ bytes: [UInt8]?) -> Bool {
    guard let bytes, bytes.count >= 3 else { return false }
    return (0...(bytes.count - 3)).contains { identifyingBytes.containsRun(Array(bytes[$0..<($0 + 3)])) }
}

private extension Array where Element == UInt8 {
    func containsRun(_ run: [UInt8]) -> Bool {
        guard run.count <= count else { return false }
        return (0...(count - run.count)).contains { Array(self[$0..<($0 + run.count)]) == run }
    }
}

@Suite struct N112TelemetryAccumulatorTests {
    @Test func publishesAsSoonAsSpeedAndRPMArriveWithGearUnknown() throws {
        #expect(accumulate([[0x41, 0x07, 0x00]]) == nil)
        let telemetry = try #require(accumulate([speedAndRPM]))
        #expect(telemetry.speedKmh == 7)
        #expect(telemetry.rpm == 1_750)
        #expect(telemetry.gear == nil)
    }

    @Test func laterGearRecordsUpdateTheGear() {
        #expect(accumulate([speedAndRPM, [0x50, 0x01]])?.gear == .engaged(1))
        #expect(accumulate([speedAndRPM, [0x50, 0x01], speedAndRPM, [0x50, 0x00]])?.gear == .neutral)
    }

    @Test func snapshotValuesStayLatchedUntilANewValue() {
        let telemetry = accumulate([snapshot, speedAndRPM, speedAndRPM, [0x56, 0x02, 0x45, 0x02]])
        #expect(telemetry?.odometerKm == 1_234.5)
        #expect(telemetry?.fuelBars == 6)
        #expect(telemetry?.topSpeedKmh == 100)
        #expect(accumulate([snapshot, speedAndRPM, [0x46, 0x05]])?.fuelBars == 5)
        #expect(accumulate([snapshot, speedAndRPM, [0x49, 0x6E, 0x00]])?.topSpeedKmh == 110)
    }

    @Test func averageSpeedIsLatchedFromTheBike() {
        #expect(accumulate([speedAndRPM])?.averageSpeedKmh == nil)
        #expect(accumulate([[0x5A, 0x0C, 0x00], speedAndRPM, speedAndRPM])?.averageSpeedKmh == 12)
    }

    @Test func odometerIsTenthsWithTheKilometreFlag() {
        #expect(accumulate([speedAndRPM, [0x4F, 0x00, 0x30, 0x39, 0x00]])?.odometerKm == 1_234.5)
        #expect(accumulate([speedAndRPM, [0x4F, 0x00, 0x30, 0x39, 0x01]])?.odometerKm == nil)
        #expect(accumulate([speedAndRPM, [0x4F, 0x00, 0x30, 0x39, 0x00], [0x4F, 0x00, 0x30, 0x39, 0x02]])?.odometerKm == nil)
    }

    @Test(arguments: Array(UInt8(1)...UInt8(8)))
    func fuelBarsOneToEightAreKept(raw: UInt8) {
        #expect(accumulate([speedAndRPM, [0x46, raw]])?.fuelBars == Int(raw))
    }

    @Test(arguments: [UInt8(0), 9, 0x10, 0xFE, 0xFF])
    func fuelOutsideTheGaugeIsUnknown(raw: UInt8) {
        #expect(accumulate([speedAndRPM, [0x46, 0x08], [0x46, raw]])?.fuelBars == nil)
    }

    @Test func fuelReadTimeIsWhenTheFuelRecordArrived() {
        let telemetry = accumulate([(readTime, speedAndRPM), (readTime.addingTimeInterval(1), [0x46, 0x07]), (readTime.addingTimeInterval(30), speedAndRPM)])
        #expect(telemetry?.fuelBars == 7)
        #expect(telemetry?.fuelReadAt == readTime.addingTimeInterval(1))
    }

    @Test func eachFuelRecordSetsItsOwnReadTime() {
        let later = readTime.addingTimeInterval(90)
        #expect(accumulate([(readTime, snapshot), (readTime, speedAndRPM), (later, [0x46, 0x05])])?.fuelReadAt == later)
    }

    @Test func noFuelRecordMeansNoReadTime() {
        #expect(accumulate([speedAndRPM, [0x4F, 0x00, 0x30, 0x39, 0x00]])?.fuelReadAt == nil)
    }

    @Test(arguments: [UInt8(0), 9, 0xFF])
    func unreadableFuelClearsTheReadTime(raw: UInt8) {
        let telemetry = accumulate([speedAndRPM, [0x46, 0x08], [0x46, raw]])
        #expect(telemetry?.fuelBars == nil)
        #expect(telemetry?.fuelReadAt == nil)
    }

    @Test func distanceToEmptyStillDecodesIfABikeSendsIt() {
        #expect(accumulate([speedAndRPM, [0x43, 0x00, 0x96]])?.distanceToEmptyKm == 150)
        #expect(accumulate([snapshot, speedAndRPM])?.distanceToEmptyKm == nil)
    }
}

@MainActor
@Suite struct RealBikeTelemetryTests {
    @Test func fuelReadTimeComesFromTheInjectedClock() {
        let harness = Harness(clock: BikeClock(now: { readTime }, sleep: { _ in try await Task.sleep(for: .seconds(3_600)) }))
        harness.connect()
        harness.notify(snapshot)
        harness.notify(speedAndRPM)
        #expect(harness.service.status.telemetry?.fuelBars == 6)
        #expect(harness.service.status.telemetry?.fuelReadAt == readTime)
    }

    @Test func telemetryArrivesBeforeAnyGearRecord() {
        let harness = Harness()
        harness.connect()
        harness.notify(snapshot)
        #expect(harness.service.status.telemetry == nil)
        harness.notify(speedAndRPM)
        #expect(harness.service.status.telemetry?.gear == nil)
        #expect(harness.service.status.telemetry?.odometerKm == 1_234.5)
        harness.notify([0x45, 0x02, 0x50, 0x01, 0x56, 0x02])
        #expect(harness.service.status.telemetry?.gear == .engaged(1))
    }

    @Test func disconnectClearsTheLatchedValues() {
        let harness = Harness()
        harness.connect()
        harness.notify(snapshot + speedAndRPM)
        #expect(harness.service.status.telemetry?.fuelBars == 6)
        harness.service.disconnect()
        #expect(harness.service.status.telemetry == nil)

        harness.service.reconnect()
        harness.transport.send(.connected(bikeID))
        harness.transport.send(.discoveredGATT(bikeID, .success(gatt)))
        harness.transport.send(.notifyStateChanged(bikeID, notifyID, .success(true)))
        harness.notify(speedAndRPM)
        let telemetry = harness.service.status.telemetry
        #expect(telemetry?.speedKmh == 7)
        #expect(telemetry?.fuelBars == nil)
        #expect(telemetry?.odometerKm == nil)
        #expect(telemetry?.topSpeedKmh == nil)
    }

    @Test func fuelAnomalyIsLoggedAndShownAsUnknown() async {
        let harness = Harness()
        harness.connect()
        harness.notify(speedAndRPM + [0x46, 0x00])
        #expect(harness.service.status.telemetry?.fuelBars == nil)
        #expect(harness.service.fields[.fuel]?.value == "Fuel: unknown (outside 1 to 8 bars)")
        let anomaly = await harness.waitForTraffic { $0.note.hasPrefix("Fuel anomaly") }
        #expect(anomaly?.bytes == [0x46, 0x00])
    }

    @Test func fieldsKeepTheRecordBytesAsReceived() {
        let harness = Harness()
        harness.connect()
        harness.notify([0x49, 0x64, 0x07, 0x56, 0x02, 0x51, 0x50, 0x00])
        #expect(harness.service.fields[.topSpeed]?.bytes == [0x49, 0x64, 0x07])
        #expect(harness.service.fields[.heartbeat]?.value == "Riding mode Sport")
        #expect(harness.service.fields[.heartbeat]?.bytes == [0x56, 0x02])
        #expect(harness.service.fields[.bestZeroToSixty]?.value == "Best 0-60 (unconfirmed)")
    }

    @Test func unconfirmedRecordsHaveNeutralLabels() {
        let harness = Harness()
        harness.connect()
        harness.notify([0x45, 0x02, 0x44, 0x00, 0x00, 0x53, 0x00, 0x54, 0x00, 0x57, 0x30])
        #expect(harness.service.fields[.warning]?.value == "Warning byte (unconfirmed)")
        #expect(harness.service.fields[.serviceReminder]?.value == "Service reminder (unconfirmed)")
        #expect(harness.service.fields[.serviceDue]?.value == "Service due (unconfirmed)")
        #expect(harness.service.fields[.tlTr]?.value == "TL/TR (unconfirmed)")
        #expect(harness.service.fields[.clusterEvent]?.value == "Cluster event (unconfirmed)")
    }
}

@MainActor
@Suite struct UniqueIDMaskingTests {
    private func assertMasked(_ harness: Harness, chunks: [[UInt8]]) async {
        let session = harness.service.trialSessions.last
        let stored = session?.received.map(\.bytes) ?? []
        #expect(stored.count == chunks.count)
        #expect(!containsIdentifyingBytes(stored.flatMap { $0 }))
        #expect(stored.flatMap { $0 }.count == chunks.flatMap { $0 }.count)
        let maskedHex = session?.received.map(\.maskedHex).joined(separator: " ") ?? ""
        #expect(maskedHex.components(separatedBy: " XX").count - 1 == N112Tag.uniqueIDPayloadLength)
        _ = await harness.waitForTraffic { $0.note.hasPrefix("Raw record 55") }
        for entry in harness.traffic {
            #expect(!containsIdentifyingBytes(entry.bytes))
            #expect(!entry.note.contains("A1"))
        }
        #expect(!containsIdentifyingBytes(harness.service.fields[.uniqueID]?.bytes))
        #expect(harness.service.fields[.uniqueID]?.maskedHex == "55 XX XX XX XX XX XX XX XX")
    }

    @Test func maskedInsideOneChunkAndTheChunkIsKept() async {
        let harness = Harness()
        harness.connect()
        let chunk: [UInt8] = [0x51, 0x50, 0x00] + syntheticUniqueID + [0x57, 0xF0]
        harness.notify(chunk)
        let stored = harness.service.trialSessions.last?.received.first
        #expect(stored?.maskedHex == "51 50 00 55 XX XX XX XX XX XX XX XX 57 F0")
        #expect(stored?.isIdentifying == false)
        let entry = await harness.waitForTraffic { $0.direction == .received }
        #expect(entry?.maskedOffsets == Set(4...11))
        #expect(entry?.isIdentifying == false)
        await assertMasked(harness, chunks: [chunk])
    }

    @Test(arguments: 1..<14)
    func maskedWhenSplitAcrossChunks(boundary: Int) async {
        let harness = Harness()
        harness.connect()
        let stream: [UInt8] = [0x51, 0x50, 0x00] + syntheticUniqueID + [0x57, 0xF0]
        let chunks = [Array(stream[..<boundary]), Array(stream[boundary...])]
        chunks.forEach(harness.notify)
        await assertMasked(harness, chunks: chunks)
        #expect(harness.service.fields[.clusterEvent]?.bytes == [0x57, 0xF0])
    }

    @Test func maskedAcrossThreeChunks() async {
        let harness = Harness()
        harness.connect()
        let chunks: [[UInt8]] = [[0x56, 0x02, 0x55, 0xA1], [0xB2, 0xC3, 0xD4], [0xE5, 0xF6, 0x17, 0x28, 0x56, 0x02]]
        chunks.forEach(harness.notify)
        await assertMasked(harness, chunks: chunks)
        #expect(harness.service.trialSessions.last?.received.map(\.maskedHex) == ["56 02 55 XX", "XX XX XX", "XX XX XX XX 56 02"])
    }
}
