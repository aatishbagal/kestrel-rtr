import BikeProtocol
import Foundation

struct MockClusterReading: Hashable {
    var speedKmh: Int
    var speedMissing: Bool
    var rpm: Int
    var gear: Int
    var odometerTenthsKm: Int
    var fuelBars: Int
    // Sent in place of the bars to give the gauge its unknown and out-of-range states.
    var unreadableFuel: UInt8? = nil
    var topSpeedKmh: Int
    var averageSpeedKmh: Int
    var warningCode: Int
    // Heartbeat 56 byte 1: 01 Urban, 02 Sport, 03 Rain, as on the bike.
    var ridingMode: UInt8 = RidingMode.sport.raw
}

// Mock-only: turns a simulated reading into N112 records shaped like the first on-bike capture, so the
// mock goes through the same parser as the real bike. One snapshot follows start; after that each
// notification carries speed and RPM, the warning byte and a heartbeat with the riding mode, with gear only
// when it changes and the average speed only while moving. It never sends distance to empty.
enum MockN112Encoder {
    static func heartbeat(_ mode: UInt8) -> [UInt8] {
        [N112Tag.heartbeat.rawValue, mode]
    }

    static func snapshot(for reading: MockClusterReading) -> [UInt8] {
        let odometer = min(max(reading.odometerTenthsKm, 0), 0xFF_FFFF)
        return [N112Tag.tlTr.rawValue, 0]
            + [N112Tag.odometer.rawValue, UInt8(odometer >> 16), UInt8((odometer >> 8) & 0xFF), UInt8(odometer & 0xFF), kilometres]
            + [N112Tag.fuel.rawValue, reading.unreadableFuel ?? byte(reading.fuelBars)]
            + [N112Tag.serviceReminder.rawValue, 0, 0]
            + [N112Tag.serviceDue.rawValue, 0]
            + [N112Tag.warning.rawValue, byte(reading.warningCode)]
            + [N112Tag.topSpeed.rawValue, byte(reading.topSpeedKmh), 0]
    }

    static func update(for reading: MockClusterReading, sendsGear: Bool) -> [UInt8] {
        let speed = reading.speedMissing ? N112Speed.noReading : byte(reading.speedKmh)
        let rpm = min(max(reading.rpm, 0), 0xFFFF)
        let average = reading.speedKmh > 0 ? [N112Tag.averageSpeed.rawValue, byte(reading.averageSpeedKmh), kilometres] : []
        let gear = sendsGear ? [N112Tag.gear.rawValue, byte(reading.gear)] : []
        return average + gear
            + [N112Tag.speed.rawValue, speed, kilometres]
            + [N112Tag.rpm.rawValue, UInt8(rpm >> 8), UInt8(rpm & 0xFF)]
            + [N112Tag.warning.rawValue, byte(reading.warningCode)]
            + heartbeat(reading.ridingMode)
    }

    private static let kilometres = N112DistanceUnit.kilometres.flag

    private static func byte(_ value: Int) -> UInt8 {
        UInt8(min(max(value, 0), 0xFE))
    }
}

// Encodes each reading, cuts the bytes into notification-sized chunks at deliberately awkward points,
// and decodes them with the real N112 stream parser.
struct MockN112Pipeline {
    static let maxChunkLength = 20

    private var rng: SeededGenerator
    private var parser = N112StreamParser()
    private var accumulator = N112TelemetryAccumulator()
    private var hasSentSnapshot = false
    private var gearAtLastUpdate: Int?
    private(set) var lastChunks: [[UInt8]] = []
    private(set) var lastFuelAnomalies: [[UInt8]] = []

    init(seed: UInt64) {
        rng = SeededGenerator(seed: seed)
    }

    mutating func reset() {
        parser.reset()
        accumulator = N112TelemetryAccumulator()
        hasSentSnapshot = false
        gearAtLastUpdate = nil
        lastChunks = []
        lastFuelAnomalies = []
    }

    // Sends the whole snapshot again with the next update.
    mutating func repeatSnapshot() {
        hasSentSnapshot = false
    }

    // The gear the bike was in at start stays unknown until the first change.
    mutating func decode(_ reading: MockClusterReading, at date: Date) -> BikeTelemetry? {
        let snapshot = hasSentSnapshot ? [] : MockN112Encoder.snapshot(for: reading)
        let sendsGear = gearAtLastUpdate.map { $0 != reading.gear } ?? false
        hasSentSnapshot = true
        gearAtLastUpdate = reading.gear
        var bytes = (snapshot + MockN112Encoder.update(for: reading, sendsGear: sendsGear))[...]
        lastChunks = []
        lastFuelAnomalies = []
        while !bytes.isEmpty {
            let length = min(Int.random(in: 1...Self.maxChunkLength, using: &rng), bytes.count)
            lastChunks.append(Array(bytes.prefix(length)))
            for event in parser.consume(bytes.prefix(length)) {
                accumulator.apply(event, at: date)
                if case .record(let record) = event, case .fuel(let raw) = record, N112TelemetryAccumulator.fuelBars(raw) == nil {
                    lastFuelAnomalies.append(record.bytes)
                }
            }
            bytes = bytes.dropFirst(length)
        }
        return accumulator.telemetry
    }
}
