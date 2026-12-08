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
    public private(set) var startedAt: Date?
    public private(set) var endedAt: Date?

    public init() {}

    public var isActive: Bool {
        state == .active
    }

    public func preview(_ route: Route?, to destination: NavigationDestination?) {
        guard state != .active else { return }
        self.route = route
        self.destination = destination
        state = .preview
        startedAt = nil
        endedAt = nil
    }

    @discardableResult
    public func start(at date: Date = .now) -> Bool {
        guard state == .preview, route != nil, destination != nil else { return false }
        state = .active
        startedAt = date
        return true
    }

    public func end(at date: Date = .now) {
        guard state == .active else { return }
        state = .ended
        endedAt = date
    }
}
