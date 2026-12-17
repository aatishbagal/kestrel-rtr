import Foundation
import Testing
@testable import RideActivity

@Suite("RideActivityState")
struct RideActivityStateTests {
    @Test
    func everySampleEncodesWithinTheBudget() throws {
        for sample in RideActivitySamples.all(relativeTo: Date(timeIntervalSince1970: 1_800_000_000)) {
            let data = try JSONEncoder().encode(sample.state)
            #expect(data.count <= RideActivityState.encodedSizeBudget, "\(sample.id) is \(data.count) bytes")
        }
    }

    @Test
    func longStreetNamesAreClipped() {
        let street = String(repeating: "Long Street ", count: 40)
        let navigation = RideActivityState.Navigation(
            arrow: .left,
            maneuverIndex: 1,
            distanceToManeuver: 100,
            street: street,
            arrival: .now,
            remainingDistance: 1000,
            status: .onRoute
        )
        #expect(navigation.street?.count == RideActivityState.maxStreetLength)
        #expect(navigation.street?.hasSuffix("…") == true)
    }

    @Test
    func roundTripsThroughJSON() throws {
        for sample in RideActivitySamples.all() {
            let data = try JSONEncoder().encode(sample.state)
            #expect(try JSONDecoder().decode(RideActivityState.self, from: data) == sample.state)
        }
    }

    @Test
    func endedAndNavigatingFlags() {
        let start = Date.now
        #expect(!RideActivitySamples.riding(start: start).isNavigating)
        #expect(RideActivitySamples.navigating(start: start, now: start, arrow: .left, distance: 10, street: nil).isNavigating)
        #expect(RideActivitySamples.ended(start: start).isEnded)
        #expect(!RideActivitySamples.ended(start: start).isNavigating)
    }
}

@Suite("RideActivityArrow")
struct RideActivityArrowTests {
    @Test
    func roundaboutReplacesEveryArrowButArrive() {
        #expect(RideActivityArrow(guidanceArrow: "left", isRoundabout: true) == .roundabout)
        #expect(RideActivityArrow(guidanceArrow: "arrive", isRoundabout: true) == .arrive)
        #expect(RideActivityArrow(guidanceArrow: "right", isRoundabout: false) == .right)
        #expect(RideActivityArrow(guidanceArrow: "roundabout", isRoundabout: false) == nil)
        #expect(RideActivityArrow(guidanceArrow: "sideways", isRoundabout: false) == nil)
    }

    @Test
    func symbolsAreDistinct() {
        let names = RideActivityArrow.allCases.map(\.symbolName)
        #expect(Set(names).count == names.count)
    }
}

@Suite("RideActivityLink")
struct RideActivityLinkTests {
    @Test
    func rideLinkRoundTrips() {
        let id = UUID()
        let url = RideActivityLink.ride(id)
        #expect(url.scheme == RideActivityLink.scheme)
        #expect(RideActivityLink.rideID(from: url) == id)
    }

    @Test
    func rejectsOtherLinks() throws {
        #expect(RideActivityLink.rideID(from: try #require(URL(string: "https://example.com/ride/\(UUID().uuidString)"))) == nil)
        #expect(RideActivityLink.rideID(from: try #require(URL(string: "kestrel://place/\(UUID().uuidString)"))) == nil)
        #expect(RideActivityLink.rideID(from: try #require(URL(string: "kestrel://ride/not-a-uuid"))) == nil)
    }
}

@Suite("RideActivityFormatting")
struct RideActivityFormattingTests {
    private let locale = Locale(identifier: "en_GB")

    @Test
    func rideDistance() {
        #expect(RideActivityFormatting.rideDistance(40, locale: locale) == "40 m")
        #expect(RideActivityFormatting.rideDistance(10_340, locale: locale) == "10.3 km")
    }

    @Test
    func guidanceDistanceRoundsToTenMetres() {
        #expect(RideActivityFormatting.guidanceDistance(74, locale: locale) == "70 m")
        #expect(RideActivityFormatting.guidanceDistance(1_430, locale: locale) == "1.4 km")
        #expect(RideActivityFormatting.guidanceDistance(-5, locale: locale) == "0 m")
    }

    @Test
    func guidanceDistancePartsJoinToTheWholeText() {
        for metres in [-5.0, 74, 996, 1_430, 99_940, 123_400] {
            let parts = RideActivityFormatting.guidanceDistanceParts(metres, locale: locale)
            #expect("\(parts.value) \(parts.unit)" == RideActivityFormatting.guidanceDistance(metres, locale: locale))
        }
    }

    @Test
    func unknownSpeedIsADash() {
        #expect(RideActivityFormatting.speedNumber(nil) == "—")
        #expect(RideActivityFormatting.speedNumber(0) == "—")
        #expect(RideActivityFormatting.speedNumber(95.6) == "96")
    }
}

@Suite("RideActivityRegistry")
@MainActor
struct RideActivityRegistryTests {
    final class Handler: RideActivityActionHandling {
        var actions: [RideActivityAction] = []
        func handle(_ action: RideActivityAction) {
            actions.append(action)
        }
    }

    @Test
    func withoutAHandlerEveryActionIsANoOp() {
        let registry = RideActivityRegistry()
        for action in RideActivityAction.allCases {
            #expect(!registry.perform(action))
        }
    }

    @Test
    func passesActionsToTheRegisteredHandler() {
        let registry = RideActivityRegistry()
        let handler = Handler()
        registry.handler = handler
        #expect(registry.perform(.endNavigation))
        #expect(handler.actions == [.endNavigation])
    }

    @Test
    func doesNotKeepTheHandlerAlive() {
        let registry = RideActivityRegistry()
        var handler: Handler? = Handler()
        registry.handler = handler
        handler = nil
        #expect(registry.handler == nil)
        #expect(!registry.perform(.endRide))
    }
}
