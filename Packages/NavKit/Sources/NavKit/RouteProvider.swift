import Foundation

public struct RouteOptions: Hashable, Codable, Sendable {
    public var avoidTolls: Bool
    public var avoidHighways: Bool

    public init(avoidTolls: Bool = false, avoidHighways: Bool = false) {
        self.avoidTolls = avoidTolls
        self.avoidHighways = avoidHighways
    }
}

public enum RouteError: Error, Hashable, Sendable {
    case noRoute
    case offline
    case throttled
    case cancelled
    case unknown
}

public protocol RouteProvider: Sendable {
    func routes(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions) async throws(RouteError) -> [Route]
}
