import Foundation

@MainActor
public final class FakePlaceSearchService: PlaceSearchService {
    public static let samplePlaces = [
        PlaceResult(name: "Shaniwar Wada", address: "Shaniwar Peth, Pune", coordinate: GeoCoordinate(latitude: 18.5195, longitude: 73.8553)),
        PlaceResult(name: "Sinhagad Fort", address: "Sinhagad Ghat Road, Pune", coordinate: GeoCoordinate(latitude: 18.3663, longitude: 73.7559)),
        PlaceResult(name: "Aga Khan Palace", address: "Kalyani Nagar, Pune", coordinate: GeoCoordinate(latitude: 18.5523, longitude: 73.9015)),
        PlaceResult(name: "Pune Airport", address: "Lohegaon, Pune", coordinate: GeoCoordinate(latitude: 18.5793, longitude: 73.9089)),
        PlaceResult(name: "Phoenix Marketcity", address: "Viman Nagar, Pune", coordinate: GeoCoordinate(latitude: 18.5622, longitude: 73.9167)),
        PlaceResult(name: "Saras Baug", address: "Sadashiv Peth, Pune", coordinate: GeoCoordinate(latitude: 18.5002, longitude: 73.8526)),
        PlaceResult(name: "Pashan Lake", address: "Pashan, Pune", coordinate: GeoCoordinate(latitude: 18.5408, longitude: 73.7833)),
        PlaceResult(name: "Lavasa", address: "Lavasa, Maharashtra", coordinate: GeoCoordinate(latitude: 18.4097, longitude: 73.5065)),
    ]

    public var places: [PlaceResult]
    public var failure: PlaceSearchError?
    public var delay: Duration
    public private(set) var queries: [String] = []

    public init(places: [PlaceResult] = samplePlaces, failure: PlaceSearchError? = nil, delay: Duration = .zero) {
        self.places = places
        self.failure = failure
        self.delay = delay
    }

    public func suggestions(for query: String, near center: GeoCoordinate?) async throws -> [PlaceSuggestion] {
        queries.append(query)
        if delay > .zero {
            try await Task.sleep(for: delay)
        }
        if let failure {
            throw failure
        }
        return places
            .filter { $0.name.localizedCaseInsensitiveContains(query) || ($0.address?.localizedCaseInsensitiveContains(query) ?? false) }
            .map { PlaceSuggestion(title: $0.name, subtitle: $0.address ?? "") }
    }

    public func resolve(_ suggestion: PlaceSuggestion, near center: GeoCoordinate?) async throws -> PlaceResult {
        if let failure {
            throw failure
        }
        guard let place = places.first(where: { $0.name == suggestion.title }) else {
            throw PlaceSearchError.notFound
        }
        return place
    }
}
