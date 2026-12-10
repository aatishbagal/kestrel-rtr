import BikeProtocol
import Foundation

// Folds decoded N112 records into the latest BikeTelemetry. Telemetry exists once speed and RPM have
// arrived. Gear, the riding mode and the values the bike sends once or rarely stay as last sent until a new
// record replaces them; fuel is applied every time the bike resends it. A new accumulator starts each
// connection.
struct N112TelemetryAccumulator {
    private var speedKmh: Double?
    private var rpm: Int?
    private var gear: Int?
    private var odometerKm: Double?
    private var fuelBars: Int?
    private var fuelReadAt: Date?
    private var distanceToEmptyKm: Int?
    private var topSpeedKmh: Int?
    private var averageSpeedKmh: Int?
    private var warningCode: Int?
    private var ridingMode: RidingMode?
    private var ridingModeChangedAt: Date?

    static let fuelAnomalyNote = "Fuel anomaly: raw value outside 1 to \(BikeTelemetry.fuelBarCount) bars, shown as unknown"

    mutating func apply(_ event: N112ParseEvent, at date: Date) {
        guard case .record(let record) = event else { return }
        switch record {
        case .speed(let speed):
            // A "no reading" record keeps the last known speed.
            if let kmh = speed.kilometresPerHour {
                speedKmh = kmh
            }
        case .rpm(let value):
            rpm = value
        case .gear(let value):
            gear = value
        case .odometer(let odometer):
            odometerKm = odometer.kilometres()
        case .fuel(let rawBars):
            fuelBars = Self.fuelBars(rawBars)
            fuelReadAt = fuelBars == nil ? nil : date
        case .distanceToEmpty(let km):
            distanceToEmptyKm = km
        case .topSpeed(let kmh, _):
            topSpeedKmh = kmh
        case .averageSpeed(let speed):
            averageSpeedKmh = speed.kilometresPerHour.map { Int($0.rounded()) } ?? averageSpeedKmh
        case .warning(let code):
            warningCode = Int(code)
        case .raw:
            // Heartbeat 56 is the only source of the mode; RPM follows the mode too slowly to be used.
            if let mode = record.ridingMode, mode != ridingMode {
                ridingMode = mode
                ridingModeChangedAt = date
            }
        case .handlebarButton:
            break
        }
    }

    // Nil for anything outside the gauge's 1 to 8 bars, including the no-reading value.
    static func fuelBars(_ raw: UInt8?) -> Int? {
        raw.map(Int.init).flatMap { BikeTelemetry.fuelBarRange.contains($0) ? $0 : nil }
    }

    var telemetry: BikeTelemetry? {
        guard let speedKmh, let rpm else { return nil }
        return BikeTelemetry(
            speedKmh: Int(speedKmh.rounded()),
            rpm: rpm,
            gear: gear.map { $0 == N112Record.neutralGear ? .neutral : .engaged($0) },
            odometerKm: odometerKm,
            fuelBars: fuelBars,
            fuelReadAt: fuelReadAt,
            distanceToEmptyKm: distanceToEmptyKm,
            topSpeedKmh: topSpeedKmh,
            averageSpeedKmh: averageSpeedKmh,
            warningCode: warningCode,
            ridingMode: ridingMode,
            ridingModeChangedAt: ridingModeChangedAt
        )
    }
}
