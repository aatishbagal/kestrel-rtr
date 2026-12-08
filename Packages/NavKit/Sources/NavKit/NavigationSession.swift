import Foundation

public struct NavigationDestination: Hashable, Codable, Sendable {
    public var name: String
    public var address: String?
    public var coordinate: GeoCoordinate

    public init(name: String, address: String? = nil, coordinate: GeoCoordinate) {
        self.name = name
        self.address = address
        self.coordinate = coordinate
    }
}

@MainActor
@Observable
public final class NavigationSession {
    public enum State: Hashable, Sendable {
        case preview
        case active
        case ended
    }

    public private(set) var state = State.preview
    public private(set) var route: Route?
    public private(set) var destination: NavigationDestination?
    public private(set) var options = RouteOptions()
    public private(set) var guidance: GuidanceEngine?
    public private(set) var startedAt: Date?
    public private(set) var endedAt: Date?

    public init() {}

    public var isActive: Bool {
        state == .active
    }

    public func preview(_ route: Route?, to destination: NavigationDestination?, options: RouteOptions = RouteOptions()) {
        guard state != .active else { return }
        self.route = route
        self.destination = destination
        self.options = options
        guidance = nil
        state = .preview
        startedAt = nil
        endedAt = nil
    }

    // Without a location provider and a route provider the session runs without guidance.
    @discardableResult
    public func start(
        at date: Date = .now,
        locations: (any LocationSampleProvider)? = nil,
        routeProvider: (any RouteProvider)? = nil,
        configuration: GuidanceConfiguration = .standard
    ) -> Bool {
        guard state == .preview, let route, let destination else { return false }
        state = .active
        startedAt = date
        if let locations, let routeProvider {
            let engine = GuidanceEngine(
                route: route,
                destination: destination.coordinate,
                options: options,
                routeProvider: routeProvider,
                configuration: configuration
            )
            engine.start(with: locations)
            guidance = engine
        }
        return true
    }

    public func end(at date: Date = .now) {
        guard state == .active else { return }
        guidance?.stop()
        state = .ended
        endedAt = date
    }
}
