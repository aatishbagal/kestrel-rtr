import BikeProtocol

// Folds decoded N112 records into the latest BikeTelemetry. Telemetry exists once speed, RPM and gear
// have each arrived; every other field stays nil until its record arrives.
struct N112TelemetryAccumulator {
    private var speedKmh: Double?
    private var rpm: Int?
    private var gear: Int?
    private var odometerKm: Double?
    private var fuelBars: Int?
    private var distanceToEmptyKm: Int?
    private var topSpeedKmh: Int?
    private var averageSpeedKmh: Int?
    private var warningCode: Int?

    mutating func apply(_ event: N112ParseEvent) {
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
            odometerKm = odometer.kilometres() ?? odometerKm
        case .fuel(let rawBars):
            fuelBars = rawBars.map(Int.init)
        case .distanceToEmpty(let km):
            distanceToEmptyKm = km
        case .topSpeed(let kmh):
            topSpeedKmh = kmh
        case .averageSpeed(let speed):
            averageSpeedKmh = speed.kilometresPerHour.map { Int($0.rounded()) } ?? averageSpeedKmh
        case .warning(let code):
            warningCode = Int(code)
        case .handlebarButton, .raw:
            break
        }
    }

    var telemetry: BikeTelemetry? {
        guard let speedKmh, let rpm, let gear else { return nil }
        return BikeTelemetry(
            speedKmh: Int(speedKmh.rounded()),
            rpm: rpm,
            gear: gear == N112Record.neutralGear ? .neutral : .engaged(gear),
            odometerKm: odometerKm,
            fuelBars: fuelBars,
            distanceToEmptyKm: distanceToEmptyKm,
            topSpeedKmh: topSpeedKmh,
            averageSpeedKmh: averageSpeedKmh,
            warningCode: warningCode
        )
    }
}
