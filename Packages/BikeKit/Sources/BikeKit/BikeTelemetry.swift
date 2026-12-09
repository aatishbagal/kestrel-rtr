public enum BikeGear: Hashable, Sendable {
    case neutral
    case engaged(Int)
}

public struct BikeTelemetry: Hashable, Sendable {
    // The cluster's fuel gauge: 1 bar at its lowest, 8 when full.
    public static let fuelBarCount = 8
    public static let fuelBarRange = 1...fuelBarCount

    public var speedKmh: Int
    public var rpm: Int
    // Nil until the bike reports a gear, which it does only when the gear changes.
    public var gear: BikeGear?
    public var odometerKm: Double?
    public var fuelBars: Int?
    public var distanceToEmptyKm: Int?
    public var topSpeedKmh: Int?
    public var averageSpeedKmh: Int?
    public var warningCode: Int?

    public init(
        speedKmh: Int,
        rpm: Int,
        gear: BikeGear?,
        odometerKm: Double? = nil,
        fuelBars: Int? = nil,
        distanceToEmptyKm: Int? = nil,
        topSpeedKmh: Int? = nil,
        averageSpeedKmh: Int? = nil,
        warningCode: Int? = nil
    ) {
        self.speedKmh = speedKmh
        self.rpm = rpm
        self.gear = gear
        self.odometerKm = odometerKm
        self.fuelBars = fuelBars
        self.distanceToEmptyKm = distanceToEmptyKm
        self.topSpeedKmh = topSpeedKmh
        self.averageSpeedKmh = averageSpeedKmh
        self.warningCode = warningCode
    }
}
