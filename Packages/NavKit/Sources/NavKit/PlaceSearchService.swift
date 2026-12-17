import Foundation

public struct PlaceSuggestion: Identifiable, Hashable, Sendable {
    public var title: String
    public var subtitle: String

    public init(title: String, subtitle: String) {
        self.title = title
        self.subtitle = subtitle
    }

    public var id: String {
        "\(title)\n\(subtitle)"
    }
}

public struct PlaceResult: Hashable, Sendable {
    public var name: String
    public var address: String?
    public var coordinate: GeoCoordinate

    public init(name: String, address: String?, coordinate: GeoCoordinate) {
        self.name = name
        self.address = address
        self.coordinate = coordinate
    }
}

public enum PlaceSearchError: Error, Hashable, Sendable {
    case offline
    case notFound
    case unknown
}

@MainActor
public protocol PlaceSearchService: AnyObject {
    func suggestions(for query: String, near center: GeoCoordinate?) async throws -> [PlaceSuggestion]
    func resolve(_ suggestion: PlaceSuggestion, near center: GeoCoordinate?) async throws -> PlaceResult
}

@MainActor
@Observable
public final class PlaceSearchModel {
    public enum Phase: Hashable, Sendable {
        case idle
        case searching
        case results
        case failed(PlaceSearchError)
    }

    public static let defaultDebounce = Duration.milliseconds(250)

    public var query = "" {
        didSet {
            if query != oldValue {
                scheduleSearch()
            }
        }
    }

    public var center: GeoCoordinate?
    public private(set) var suggestions: [PlaceSuggestion] = []
    public private(set) var phase = Phase.idle

    @ObservationIgnored private let service: any PlaceSearchService
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private(set) var searchTask: Task<Void, Never>?

    public init(service: any PlaceSearchService, debounce: Duration = defaultDebounce) {
        self.service = service
        self.debounce = debounce
    }

    public var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func resolve(_ suggestion: PlaceSuggestion) async throws -> PlaceResult {
        try await service.resolve(suggestion, near: center)
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let query = trimmedQuery
        guard !query.isEmpty else {
            searchTask = nil
            suggestions = []
            phase = .idle
            return
        }
        phase = .searching
        searchTask = Task { [service, debounce, center] in
            do {
                try await Task.sleep(for: debounce)
            } catch {
                return
            }
            do {
                let found = try await service.suggestions(for: query, near: center)
                guard !Task.isCancelled else { return }
                suggestions = found
                phase = .results
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                suggestions = []
                phase = .failed(error as? PlaceSearchError ?? .unknown)
            }
        }
    }
}
