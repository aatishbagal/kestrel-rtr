import Foundation
import MapKit

@MainActor
public final class MapKitPlaceSearchService: NSObject, PlaceSearchService {
    static let searchRegionMetres: CLLocationDistance = 50_000

    private let completer = MKLocalSearchCompleter()
    private var completions: [String: MKLocalSearchCompletion] = [:]
    private var pending: CheckedContinuation<[PlaceSuggestion], any Error>?

    override public init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    public func suggestions(for query: String, near center: GeoCoordinate?) async throws -> [PlaceSuggestion] {
        finishPending(with: .failure(CancellationError()))
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            completer.cancel()
            return []
        }
        if let center {
            completer.region = Self.region(around: center)
        }
        if completer.queryFragment == query, !completer.isSearching {
            return store(completer.results)
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                completer.queryFragment = query
            }
        } onCancel: {
            Task { @MainActor in
                self.finishPending(with: .failure(CancellationError()))
            }
        }
    }

    public func resolve(_ suggestion: PlaceSuggestion, near center: GeoCoordinate?) async throws -> PlaceResult {
        let request: MKLocalSearch.Request
        if let completion = completions[suggestion.id] {
            request = MKLocalSearch.Request(completion: completion)
        } else {
            request = MKLocalSearch.Request()
            request.naturalLanguageQuery = [suggestion.title, suggestion.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        request.resultTypes = [.address, .pointOfInterest]
        if let center {
            request.region = Self.region(around: center)
        }
        let response: MKLocalSearch.Response
        do {
            response = try await MKLocalSearch(request: request).start()
        } catch {
            throw Self.searchError(for: error)
        }
        guard let item = response.mapItems.first else { throw PlaceSearchError.notFound }
        let address = item.address?.shortAddress ?? (suggestion.subtitle.isEmpty ? nil : suggestion.subtitle)
        return PlaceResult(
            name: item.name ?? suggestion.title,
            address: address,
            coordinate: GeoCoordinate(item.location.coordinate)
        )
    }

    static func region(around center: GeoCoordinate) -> MKCoordinateRegion {
        MKCoordinateRegion(center: center.locationCoordinate, latitudinalMeters: searchRegionMetres, longitudinalMeters: searchRegionMetres)
    }

    nonisolated static func searchError(for error: any Error) -> any Error {
        switch AppleRouteProvider.routeError(for: error) {
        case .cancelled: CancellationError()
        case .offline: PlaceSearchError.offline
        case .noRoute: PlaceSearchError.notFound
        case .throttled, .unknown: PlaceSearchError.unknown
        }
    }

    private func store(_ results: [MKLocalSearchCompletion]) -> [PlaceSuggestion] {
        completions = [:]
        return results.map { completion in
            let suggestion = PlaceSuggestion(title: completion.title, subtitle: completion.subtitle)
            completions[suggestion.id] = completion
            return suggestion
        }
    }

    private func finishPending(with result: Result<[PlaceSuggestion], any Error>) {
        guard let pending else { return }
        self.pending = nil
        pending.resume(with: result)
    }
}

extension MapKitPlaceSearchService: MKLocalSearchCompleterDelegate {
    nonisolated public func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            finishPending(with: .success(store(self.completer.results)))
        }
    }

    nonisolated public func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        let searchError = Self.searchError(for: error)
        MainActor.assumeIsolated {
            finishPending(with: .failure(searchError))
        }
    }
}
