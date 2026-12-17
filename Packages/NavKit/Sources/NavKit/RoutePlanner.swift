import Foundation

@MainActor
@Observable
public final class RoutePlanner {
    public enum Phase: Hashable, Sendable {
        case idle
        case loading
        case loaded
        case failed(RouteError)
        case needsLocation
    }

    public private(set) var destination: NavigationDestination?
    public private(set) var routes: [Route] = []
    public private(set) var phase = Phase.idle

    public var options: RouteOptions {
        didSet {
            if options != oldValue {
                requestRoute()
            }
        }
    }

    @ObservationIgnored private let provider: any RouteProvider
    @ObservationIgnored private let origin: @MainActor () async -> GeoCoordinate?
    @ObservationIgnored private(set) var requestTask: Task<Void, Never>?

    public init(provider: any RouteProvider, options: RouteOptions = RouteOptions(), origin: @escaping @MainActor () async -> GeoCoordinate?) {
        self.provider = provider
        self.options = options
        self.origin = origin
    }

    public var route: Route? {
        routes.first
    }

    public func plan(to destination: NavigationDestination, options: RouteOptions) {
        self.destination = destination
        if self.options == options {
            requestRoute()
        } else {
            self.options = options
        }
    }

    public func rename(destinationTo name: String) {
        destination?.name = name
    }

    public func retry() {
        requestRoute()
    }

    public func clear() {
        requestTask?.cancel()
        requestTask = nil
        destination = nil
        routes = []
        phase = .idle
    }

    private func requestRoute() {
        requestTask?.cancel()
        guard let destination else { return }
        routes = []
        phase = .loading
        requestTask = Task { [provider, origin, options] in
            guard let start = await origin() else {
                if !Task.isCancelled {
                    phase = .needsLocation
                }
                return
            }
            guard !Task.isCancelled else { return }
            do throws(RouteError) {
                let found = try await provider.routes(from: start, to: destination.coordinate, options: options)
                guard !Task.isCancelled else { return }
                routes = found
                phase = .loaded
            } catch {
                guard !Task.isCancelled, error != .cancelled else { return }
                phase = .failed(error)
            }
        }
    }
}
