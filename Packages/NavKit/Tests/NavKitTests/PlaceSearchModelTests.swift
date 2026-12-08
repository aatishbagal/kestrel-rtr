import Foundation
import Testing
@testable import NavKit

@MainActor
@Suite("PlaceSearchModel")
struct PlaceSearchModelTests {
    @Test func typingQuicklyOnlySearchesTheLastQuery() async {
        let service = FakePlaceSearchService()
        let model = PlaceSearchModel(service: service, debounce: .milliseconds(50))

        model.query = "S"
        model.query = "Si"
        model.query = "Sin"
        #expect(model.phase == .searching)
        await model.searchTask?.value

        #expect(service.queries == ["Sin"])
        #expect(model.suggestions.map(\.title) == ["Sinhagad Fort"])
        #expect(model.phase == .results)
    }

    @Test func queriesAfterTheDebounceAreEachSearched() async {
        let service = FakePlaceSearchService()
        let model = PlaceSearchModel(service: service, debounce: .milliseconds(10))

        model.query = "Pune"
        await model.searchTask?.value
        model.query = "Airport"
        await model.searchTask?.value

        #expect(service.queries == ["Pune", "Airport"])
        #expect(model.suggestions.map(\.title) == ["Pune Airport"])
    }

    @Test func clearingTheQueryCancelsAndEmpties() async {
        let service = FakePlaceSearchService()
        let model = PlaceSearchModel(service: service, debounce: .milliseconds(10))

        model.query = "Pune"
        await model.searchTask?.value
        let pending = model.searchTask
        model.query = "   "

        #expect(model.suggestions.isEmpty)
        #expect(model.phase == .idle)
        #expect(model.searchTask == nil)
        await pending?.value
        #expect(service.queries == ["Pune"])
    }

    @Test func failuresSurfaceAsPhase() async {
        let model = PlaceSearchModel(service: FakePlaceSearchService(failure: .offline), debounce: .milliseconds(10))

        model.query = "Sinhagad"
        await model.searchTask?.value

        #expect(model.phase == .failed(.offline))
        #expect(model.suggestions.isEmpty)
    }

    @Test func resolvesSuggestionToPlace() async throws {
        let model = PlaceSearchModel(service: FakePlaceSearchService())
        let place = try await model.resolve(PlaceSuggestion(title: "Shaniwar Wada", subtitle: "Shaniwar Peth, Pune"))

        #expect(place.coordinate == GeoCoordinate(latitude: 18.5195, longitude: 73.8553))
        #expect(place.address == "Shaniwar Peth, Pune")
    }
}
