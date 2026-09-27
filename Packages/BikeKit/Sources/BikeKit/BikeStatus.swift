public struct BikeStatus: Hashable, Sendable {
    public let connection: BikeConnectionState
    public let telemetry: BikeTelemetry?

    public init(connection: BikeConnectionState, telemetry: BikeTelemetry? = nil) {
        self.connection = connection
        self.telemetry = connection == .connected ? telemetry : nil
    }

    public static let disconnected = BikeStatus(connection: .disconnected)
}
