public enum BikeGear: Hashable, Sendable {
    case neutral
    case engaged(Int)
}

public struct BikeTelemetry: Hashable, Sendable {
    public var speedKmh: Int
    public var rpm: Int
    public var gear: BikeGear

    public init(speedKmh: Int, rpm: Int, gear: BikeGear) {
        self.speedKmh = speedKmh
        self.rpm = rpm
        self.gear = gear
    }
}
