import Foundation
#if os(iOS)
import ActivityKit
#endif

public struct RideActivityAttributes: Codable, Hashable, Sendable {
    public enum RideKind: String, Codable, Hashable, Sendable {
        case auto
        case sortie
    }

    public typealias ContentState = RideActivityState

    public var rideStartDate: Date
    public var rideKind: RideKind

    public init(rideStartDate: Date, rideKind: RideKind) {
        self.rideStartDate = rideStartDate
        self.rideKind = rideKind
    }
}

#if os(iOS)
extension RideActivityAttributes: ActivityAttributes {}
#endif
