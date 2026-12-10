import BikeProtocol
import Foundation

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
    // When the bike last sent the fuel bars. It sends them after START and again whenever the bar count
    // changes, so this is the time of the latest reading, not a live clock.
    public var fuelReadAt: Date?
    public var distanceToEmptyKm: Int?
    public var topSpeedKmh: Int?
    public var averageSpeedKmh: Int?
    public var warningCode: Int?
    // From heartbeat 56. Nil until the bike has sent one in this connection; unknown values stay unknown.
    public var ridingMode: RidingMode?
    // When the heartbeat last carried a different mode, or the first heartbeat of the connection.
    public var ridingModeChangedAt: Date?

    public init(
        speedKmh: Int,
        rpm: Int,
        gear: BikeGear?,
        odometerKm: Double? = nil,
        fuelBars: Int? = nil,
        fuelReadAt: Date? = nil,
        distanceToEmptyKm: Int? = nil,
        topSpeedKmh: Int? = nil,
        averageSpeedKmh: Int? = nil,
        warningCode: Int? = nil,
        ridingMode: RidingMode? = nil,
        ridingModeChangedAt: Date? = nil
    ) {
        self.speedKmh = speedKmh
        self.rpm = rpm
        self.gear = gear
        self.odometerKm = odometerKm
        self.fuelBars = fuelBars
        self.fuelReadAt = fuelReadAt
        self.distanceToEmptyKm = distanceToEmptyKm
        self.topSpeedKmh = topSpeedKmh
        self.averageSpeedKmh = averageSpeedKmh
        self.warningCode = warningCode
        self.ridingMode = ridingMode
        self.ridingModeChangedAt = ridingModeChangedAt
    }
}
