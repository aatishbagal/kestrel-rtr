import BikeProtocol

struct MockClusterReading: Hashable {
    var speedKmh: Int
    var speedMissing: Bool
    var rpm: Int
    var gear: Int
    var odometerTenthsKm: Int
    var fuelBars: Int
    var distanceToEmptyKm: Int
    var topSpeedKmh: Int
    var averageSpeedKmh: Int
    var warningCode: Int
}

// Mock-only: turns a simulated reading into N112 records, so the mock goes through the same parser the
// Bluetooth service will use. It follows the documented layouts, not a capture of the bike.
enum MockN112Encoder {
    static func records(for reading: MockClusterReading) -> [UInt8] {
        let speed = reading.speedMissing ? N112Speed.noReading : byte(reading.speedKmh)
        let odometer = min(max(reading.odometerTenthsKm, 0), 0xFF_FFFF)
        let rpm = min(max(reading.rpm, 0), 0xFFFF)
        let range = min(max(reading.distanceToEmptyKm, 0), 0xFFFF)
        return [N112Tag.speed.rawValue, speed, kilometres]
            + [N112Tag.rpm.rawValue, UInt8(rpm >> 8), UInt8(rpm & 0xFF)]
            + [N112Tag.gear.rawValue, byte(reading.gear)]
            + [N112Tag.odometer.rawValue, UInt8(odometer >> 16), UInt8((odometer >> 8) & 0xFF), UInt8(odometer & 0xFF), kilometres]
            + [N112Tag.fuel.rawValue, byte(reading.fuelBars)]
            + [N112Tag.distanceToEmpty.rawValue, UInt8(range >> 8), UInt8(range & 0xFF)]
            + [N112Tag.topSpeed.rawValue, byte(reading.topSpeedKmh), kilometres]
            + [N112Tag.averageSpeed.rawValue, byte(reading.averageSpeedKmh), kilometres]
            + [N112Tag.warning.rawValue, byte(reading.warningCode)]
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
    private(set) var lastChunks: [[UInt8]] = []

    init(seed: UInt64) {
        rng = SeededGenerator(seed: seed)
    }

    mutating func reset() {
        parser.reset()
        accumulator = N112TelemetryAccumulator()
        lastChunks = []
    }

    mutating func decode(_ reading: MockClusterReading) -> BikeTelemetry? {
        var bytes = MockN112Encoder.records(for: reading)[...]
        lastChunks = []
        while !bytes.isEmpty {
            let length = min(Int.random(in: 1...Self.maxChunkLength, using: &rng), bytes.count)
            lastChunks.append(Array(bytes.prefix(length)))
            for event in parser.consume(bytes.prefix(length)) {
                accumulator.apply(event)
            }
            bytes = bytes.dropFirst(length)
        }
        return accumulator.telemetry
    }
}
