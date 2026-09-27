public enum BikeConnectionState: Hashable, Sendable {
    case disconnected
    case connecting
    case connected

    public func canTransition(to next: BikeConnectionState) -> Bool {
        switch (self, next) {
        case (.disconnected, .connecting),
             (.connecting, .connected),
             (.connecting, .disconnected),
             (.connected, .disconnected):
            true
        default:
            false
        }
    }
}
