import Foundation
import NavKit
import Testing
import UIKit
@testable import Kestrel

private let british = Locale(identifier: "en_GB")

private func maneuver(
    _ type: ManeuverType,
    street: String? = nil,
    instruction: String = "",
    isRoundabout: Bool = false,
    at latitude: Double = 30.01
) -> Maneuver {
    Maneuver(
        stepIndex: 1,
        type: type,
        instruction: instruction,
        streetName: street,
        isRoundabout: isRoundabout,
        coordinate: GeoCoordinate(latitude: latitude, longitude: 0),
        distanceAlongRoute: 1200
    )
}

private func event(_ kind: GuidanceEvent.Kind) -> GuidanceEvent {
    GuidanceEvent(kind, date: .now)
}

@Suite("Guidance arrow symbols")
struct GuidanceArrowSymbolTests {
    @Test(arguments: GuidanceArrow.allCases)
    func everyArrowHasASystemSymbol(_ arrow: GuidanceArrow) {
        let name = GuidanceArrowSymbol.name(for: arrow)
        #expect(UIImage(systemName: name) != nil, "\(name) is not an SF Symbol")
    }

    @Test func everyArrowHasItsOwnSymbol() {
        let names = GuidanceArrow.allCases.map { GuidanceArrowSymbol.name(for: $0) }
        #expect(Set(names).count == GuidanceArrow.allCases.count)
    }

    @Test func roundaboutsUseTheRoundaboutSymbolExceptOnArrival() {
        for arrow in GuidanceArrow.allCases where arrow != .arrive {
            #expect(GuidanceArrowSymbol.name(for: arrow, isRoundabout: true) == GuidanceArrowSymbol.roundabout)
        }
        #expect(GuidanceArrowSymbol.name(for: .arrive, isRoundabout: true) == GuidanceArrowSymbol.name(for: .arrive))
        #expect(UIImage(systemName: GuidanceArrowSymbol.roundabout) != nil)
    }

    @Test func maneuverUsesItsArrowAndFlag() {
        #expect(maneuver(.right).symbolName == "arrow.turn.up.right")
        #expect(maneuver(.slightLeft, isRoundabout: true).symbolName == GuidanceArrowSymbol.roundabout)
    }
}

@Suite("Guidance formatting")
struct GuidanceFormattingTests {
    @Test(arguments: [
        (0.0, "0 m"),
        (-20, "0 m"),
        (4, "0 m"),
        (6, "10 m"),
        (204, "200 m"),
        (994, "990 m"),
        (995, "1.0 km"),
        (1000, "1.0 km"),
        (1234, "1.2 km"),
        (99_940, "99.9 km"),
        (99_999, "100 km"),
        (1_234_567, "1,235 km"),
    ])
    func shownDistance(_ metres: Double, _ expected: String) {
        #expect(GuidanceFormatting.distance(metres, locale: british) == expected)
    }

    @Test(arguments: [
        (0.0, "0 metres"),
        (4, "0 metres"),
        (49, "50 metres"),
        (96, "100 metres"),
        (198, "200 metres"),
        (497, "500 metres"),
        (980, "1 kilometre"),
        (1000, "1 kilometre"),
        (1499, "1.5 kilometres"),
        (12_310, "12.3 kilometres"),
        (250_000, "250 kilometres"),
    ])
    func spokenDistance(_ metres: Double, _ expected: String) {
        #expect(GuidanceFormatting.spokenDistance(metres, locale: british) == expected)
    }

    @Test(arguments: [
        (0.0, 0.0),
        (-5, 0),
        (.infinity, 0),
        (1, 1),
        (29, 1),
        (89, 1),
        (90, 2),
        (3600, 60),
    ])
    func minutesRound(_ seconds: TimeInterval, _ minutes: Double) {
        #expect(GuidanceFormatting.roundedMinutes(seconds) == minutes)
    }

    @Test func remainingTimeAtBoundaries() {
        #expect(GuidanceFormatting.remainingTime(29, locale: british) == "1 min")
        #expect(GuidanceFormatting.remainingTime(3600, locale: british) == "1 hr")
        #expect(GuidanceFormatting.remainingTime(3660, locale: british) == "1 hr, 1 min")
        #expect(GuidanceFormatting.remainingTime(30 * 3600, locale: british) == "30 hrs")
        #expect(GuidanceFormatting.spokenTime(720, locale: british) == "12 minutes")
        #expect(GuidanceFormatting.spokenTime(3660, locale: british) == "1 hour, 1 minute")
    }

    @Test func zeroRemainingTimeStillReadsAsMinutes() {
        #expect(GuidanceFormatting.remainingTime(0, locale: british).contains("0"))
    }
}

@Suite("Guidance phrasing")
struct GuidancePhrasingTests {
    @Test func approachingTurnNamesTheStreet() {
        let line = GuidancePhrasing.spokenLine(
            for: .approachingManeuver(maneuver(.right, street: "East Lane"), announcementDistance: 200, distance: 198),
            locale: british
        )
        #expect(line == "In 200 metres, turn right onto East Lane")
    }

    @Test func approachingWithoutStreetStopsAtTheAction() {
        let line = GuidancePhrasing.spokenLine(for: .approachingManeuver(maneuver(.left), announcementDistance: 500, distance: 503), locale: british)
        #expect(line == "In 500 metres, turn left")
    }

    @Test func approachingRoundaboutUsesTheRouteWording() {
        let roundabout = maneuver(
            .slightLeft,
            street: "Circle Road",
            instruction: "At the roundabout, take the second exit onto Circle Road",
            isRoundabout: true
        )
        let line = GuidancePhrasing.spokenLine(for: .approachingManeuver(roundabout, announcementDistance: 200, distance: 190), locale: british)
        #expect(line == "In 200 metres, at the roundabout, take the second exit onto Circle Road")
        #expect(GuidancePhrasing.spokenLine(for: .maneuverNow(roundabout)) == "Enter the roundabout")
    }

    @Test func approachingArrival() {
        let line = GuidancePhrasing.spokenLine(for: .approachingManeuver(maneuver(.arrive, street: "Ignored"), announcementDistance: 200, distance: 200), locale: british)
        #expect(line == "In 200 metres, arrive at your destination")
    }

    @Test(arguments: [
        (ManeuverType.continue, "Continue straight"),
        (.slightRight, "Bear right"),
        (.right, "Turn right"),
        (.sharpRight, "Turn sharp right"),
        (.slightLeft, "Bear left"),
        (.left, "Turn left"),
        (.sharpLeft, "Turn sharp left"),
        (.uTurn, "Make a U-turn"),
    ])
    func maneuverNowIsShort(_ type: ManeuverType, _ expected: String) {
        #expect(GuidancePhrasing.spokenLine(for: .maneuverNow(maneuver(type, street: "East Lane"))) == expected)
    }

    @Test func statusEvents() {
        #expect(GuidancePhrasing.spokenLine(for: .rerouting) == "Rerouting")
        #expect(GuidancePhrasing.spokenLine(for: .rerouted) == "New route found")
        #expect(GuidancePhrasing.spokenLine(for: .rerouteFailed(.offline)) == "Cannot find a route")
        #expect(GuidancePhrasing.spokenLine(for: .arrived) == "You have arrived")
        #expect(GuidancePhrasing.spokenLine(for: .offRoute) == nil)
        #expect(GuidancePhrasing.spokenLine(for: .passedManeuver(maneuver(.right))) == nil)
    }

    @Test func bannerReadsAsASentenceWithUnits() {
        let next = UpcomingManeuver(maneuver: maneuver(.right, street: "East Lane"), distance: 204)
        let following = UpcomingManeuver(maneuver: maneuver(.left, street: "Long Road"), distance: 260)
        let sentence = GuidancePhrasing.bannerAccessibility(next: next, following: following, locale: british)
        #expect(sentence == "In 200 metres, turn right onto East Lane. Then turn left onto Long Road.")
    }

    @Test func panelReadsAsASentenceWithUnits() {
        let arrival = Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: .current, year: 2026, month: 12, day: 9, hour: 18, minute: 42))!
        let sentence = GuidancePhrasing.panelAccessibility(arrival: arrival, remainingTime: 720, remainingDistance: 4321, locale: british)
        #expect(sentence == "Arrival at 18:42. 12 minutes and 4.3 kilometres remaining.")
    }

    @Test func bannerTitleFallsBackToTheAction() {
        #expect(GuidancePhrasing.title(for: maneuver(.right, street: "East Lane")) == "East Lane")
        #expect(GuidancePhrasing.title(for: maneuver(.right, street: "  ")) == "Turn right")
        #expect(GuidancePhrasing.title(for: maneuver(.arrive)) == "Destination")
    }
}

@MainActor
final class FakeSynthesizer: SpeechSynthesizing {
    var onFinish: ((UUID) -> Void)?
    private(set) var spoken: [String] = []
    private(set) var stopCount = 0
    private(set) var releaseCount = 0
    private var currentID: UUID?
    private var cancelled: [UUID] = []

    var isSpeaking: Bool { currentID != nil }

    func speak(_ text: String, id: UUID) {
        spoken.append(text)
        currentID = id
    }

    func stop() {
        stopCount += 1
        if let currentID {
            cancelled.append(currentID)
        }
        currentID = nil
    }

    func releaseAudio() {
        releaseCount += 1
    }

    func finishCurrent() {
        guard let id = currentID else { return }
        currentID = nil
        onFinish?(id)
    }

    func deliverCancellations() {
        let ids = cancelled
        cancelled = []
        for id in ids {
            onFinish?(id)
        }
    }
}

@MainActor
@Suite("VoiceGuide")
struct VoiceGuideTests {
    let synthesizer = FakeSynthesizer()
    let defaults: UserDefaults

    init() {
        let suite = "kestrel.tests.voice.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeGuide() -> VoiceGuide {
        VoiceGuide(synthesizer: synthesizer, defaults: defaults, locale: british)
    }

    private let right = maneuver(.right, street: "East Lane", at: 30.01)
    private let left = maneuver(.left, street: "Long Road", at: 30.02)

    private func approaching(_ maneuver: Maneuver, _ threshold: Double) -> GuidanceEvent {
        event(.approachingManeuver(maneuver, announcementDistance: threshold, distance: threshold))
    }

    @Test func speaksWhenTheSettingIsMissingOrOn() {
        let guide = makeGuide()
        guide.handle(approaching(right, 500))
        #expect(synthesizer.spoken == ["In 500 metres, turn right onto East Lane"])
        #expect(guide.lastSpokenLine == "In 500 metres, turn right onto East Lane")
    }

    @Test func respectsTheVoiceGuidanceSetting() {
        defaults.set(false, forKey: SettingsKeys.voiceGuidance)
        let guide = makeGuide()
        guide.handle(approaching(right, 500))
        guide.handle(event(.maneuverNow(right)))
        guide.handle(event(.arrived))
        #expect(synthesizer.spoken.isEmpty)

        defaults.set(true, forKey: SettingsKeys.voiceGuidance)
        guide.handle(approaching(left, 500))
        #expect(synthesizer.spoken == ["In 500 metres, turn left onto Long Road"])
    }

    @Test func turningTheSettingOffSilencesTheNextInstruction() {
        let guide = makeGuide()
        guide.handle(approaching(right, 500))
        defaults.set(false, forKey: SettingsKeys.voiceGuidance)
        guide.handle(event(.maneuverNow(right)))
        #expect(synthesizer.spoken.count == 1)
        #expect(synthesizer.stopCount == 1)
    }

    @Test func respectsTheSessionMuteWithoutChangingTheSetting() {
        let guide = makeGuide()
        guide.handle(approaching(right, 500))
        guide.isMuted = true
        #expect(synthesizer.stopCount == 1)
        guide.handle(approaching(right, 200))
        guide.handle(event(.maneuverNow(right)))
        #expect(synthesizer.spoken.count == 1)
        #expect(defaults.object(forKey: SettingsKeys.voiceGuidance) == nil)

        guide.isMuted = false
        guide.handle(approaching(left, 500))
        #expect(synthesizer.spoken.last == "In 500 metres, turn left onto Long Road")
    }

    @Test func aNewerInstructionReplacesAStalePendingOne() {
        let guide = makeGuide()
        guide.handle(approaching(right, 500))
        guide.handle(event(.rerouting))
        guide.handle(event(.rerouted))
        #expect(guide.pending?.text == "New route found")

        synthesizer.finishCurrent()
        #expect(synthesizer.spoken == ["In 500 metres, turn right onto East Lane", "New route found"])
        #expect(guide.pending == nil)
    }

    @Test func neverRepeatsAnInstructionForTheSameManeuverAndThreshold() {
        let guide = makeGuide()
        guide.handle(approaching(right, 200))
        synthesizer.finishCurrent()
        guide.handle(approaching(right, 200))
        guide.handle(event(.maneuverNow(right)))
        synthesizer.finishCurrent()
        guide.handle(event(.maneuverNow(right)))
        guide.handle(approaching(right, 50))

        #expect(synthesizer.spoken == [
            "In 200 metres, turn right onto East Lane",
            "Turn right",
            "In 50 metres, turn right onto East Lane",
        ])
    }

    @Test func turnNowInterruptsADistanceReminder() {
        let guide = makeGuide()
        guide.handle(approaching(right, 50))
        guide.handle(event(.maneuverNow(right)))

        #expect(synthesizer.stopCount == 1)
        #expect(synthesizer.spoken == ["In 50 metres, turn right onto East Lane", "Turn right"])
        #expect(guide.speaking?.kind == .now)

        synthesizer.deliverCancellations()
        #expect(guide.speaking?.text == "Turn right")
    }

    @Test func turnNowWaitsBehindAStatusLine() {
        let guide = makeGuide()
        guide.handle(event(.rerouted))
        guide.handle(event(.maneuverNow(right)))

        #expect(synthesizer.stopCount == 0)
        #expect(guide.pending?.text == "Turn right")
        synthesizer.finishCurrent()
        #expect(synthesizer.spoken == ["New route found", "Turn right"])
    }

    @Test func reroutingIsSpokenOncePerDeviation() {
        let guide = makeGuide()
        let attempts: [(GuidanceEvent.Kind, RouteStatus)] = [
            (.offRoute, .offRoute), (.rerouting, .rerouting), (.rerouteFailed(.offline), .offRoute),
            (.rerouting, .rerouting), (.rerouteFailed(.offline), .rerouteFailed),
            (.rerouting, .rerouting), (.rerouteFailed(.offline), .rerouteFailed),
        ]
        for (kind, status) in attempts {
            guide.handle(event(kind), status: status)
            synthesizer.finishCurrent()
        }
        #expect(synthesizer.spoken == ["Rerouting", "Cannot find a route"])

        guide.handle(event(.rerouted))
        synthesizer.finishCurrent()
        guide.handle(event(.rerouting))
        synthesizer.finishCurrent()
        #expect(synthesizer.spoken == ["Rerouting", "Cannot find a route", "New route found", "Rerouting"])
    }

    @Test func releasesAudioOnlyWhenNothingIsLeftToSay() {
        let guide = makeGuide()
        guide.handle(approaching(right, 500))
        guide.handle(event(.rerouted))
        synthesizer.finishCurrent()
        #expect(synthesizer.releaseCount == 0)
        synthesizer.finishCurrent()
        #expect(synthesizer.releaseCount == 1)
    }

    @Test func stopSilencesAndReleasesAudio() {
        let guide = makeGuide()
        guide.handle(approaching(right, 500))
        guide.handle(event(.rerouted))
        guide.stop()
        #expect(guide.pending == nil)
        #expect(synthesizer.stopCount == 1)
        synthesizer.deliverCancellations()
        #expect(synthesizer.releaseCount == 1)
        #expect(synthesizer.spoken.count == 1)
    }

    @Test func followsAnEngine() async {
        let guide = makeGuide()
        let fixture = RouteFixtures.oneRightTurn
        let engine = GuidanceEngine(route: fixture.route, destination: fixture.destination.coordinate, routeProvider: FakeRouteProvider())
        guide.follow(engine)
        var replay = RouteReplay(
            route: fixture.route,
            options: RouteReplay.Options(startOffset: fixture.route.distance - 5),
            startDate: .now
        )
        while let sample = replay.nextSample() {
            engine.ingest(sample)
        }
        for _ in 0..<50 where !synthesizer.spoken.contains("You have arrived") {
            await Task.yield()
        }
        #expect(engine.state.status == .arrived)
        #expect(synthesizer.spoken.last == "You have arrived")
    }

    @Test func spokenFailureWaitsForTheEngineToStopRetrying() {
        let guide = makeGuide()
        guide.handle(event(.rerouteFailed(.offline)), status: .offRoute)
        guide.handle(event(.rerouteFailed(.offline)))
        #expect(synthesizer.spoken.isEmpty)
        guide.handle(event(.rerouteFailed(.offline)), status: .rerouteFailed)
        #expect(synthesizer.spoken == ["Cannot find a route"])
    }
}

@Suite("Navigation camera")
struct NavigationCameraTests {
    @Test func cruisingZoomFollowsSpeed() {
        #expect(NavigationCamera.cameraDistance(toManeuver: nil, speed: nil) == NavigationCamera.slowCruiseDistance)
        #expect(NavigationCamera.cameraDistance(toManeuver: nil, speed: 0) == NavigationCamera.slowCruiseDistance)
        #expect(NavigationCamera.cameraDistance(toManeuver: nil, speed: 200 / 3.6) == NavigationCamera.fastCruiseDistance)
        let middle = NavigationCamera.cameraDistance(toManeuver: nil, speed: 55 / 3.6)
        #expect(middle > NavigationCamera.slowCruiseDistance && middle < NavigationCamera.fastCruiseDistance)
    }

    @Test func farManeuversDoNotZoomIn() {
        let speed = 60 / 3.6
        let cruise = NavigationCamera.cameraDistance(toManeuver: nil, speed: speed)
        #expect(NavigationCamera.cameraDistance(toManeuver: 2000, speed: speed) == cruise)
        #expect(NavigationCamera.cameraDistance(toManeuver: NavigationCamera.zoomInStart, speed: speed) == cruise)
    }

    @Test func zoomsInSteadilyAsTheManeuverApproaches() {
        let speed = 60 / 3.6
        let distances = [400.0, 300, 200, 100, 60, 20, 0].map { NavigationCamera.cameraDistance(toManeuver: $0, speed: speed) }
        #expect(zip(distances, distances.dropFirst()).allSatisfy { $0 >= $1 })
        #expect(distances.first! > distances.last!)
        #expect(distances.last == NavigationCamera.maneuverDistance)
        #expect(NavigationCamera.cameraDistance(toManeuver: NavigationCamera.zoomInEnd, speed: speed) == NavigationCamera.maneuverDistance)
    }

    @Test func neverZoomsOutForAManeuverWhenAlreadyClose() {
        let slow = NavigationCamera.cameraDistance(toManeuver: 0, speed: 0)
        #expect(slow == min(NavigationCamera.maneuverDistance, NavigationCamera.slowCruiseDistance))
    }

    @Test func headingFollowsTheRoute() throws {
        let geometry = RouteGeometry(coordinates: RouteFixtures.oneRightTurn.route.coordinates)
        let north = try #require(NavigationCamera.heading(on: geometry, at: 500))
        let east = try #require(NavigationCamera.heading(on: geometry, at: 1600))
        #expect(abs(GeoMath.headingChange(from: 0, to: north)) < 1)
        #expect(abs(GeoMath.headingChange(from: 90, to: east)) < 1)
    }

    @Test func travelledPartOfTheRouteIsHidden() throws {
        let geometry = RouteGeometry(coordinates: RouteFixtures.oneRightTurn.route.coordinates)
        #expect(NavigationCamera.remainingCoordinates(of: geometry, from: 0) == geometry.coordinates)

        let remaining = NavigationCamera.remainingCoordinates(of: geometry, from: 610)
        let start = try #require(remaining.first)
        #expect(abs(GeoMath.distance(start, try #require(geometry.coordinate(atDistance: 610)))) < 0.01)
        #expect(remaining.last == geometry.coordinates.last)
        let remainingLength = RouteGeometry(coordinates: remaining).length
        #expect(abs(remainingLength - (geometry.length - 610)) < 1)
    }
}

@Suite("Navigation camera state")
struct NavigationCameraStateTests {
    @Test func startsFollowing() {
        let state = NavigationCameraState()
        #expect(state.isFollowing)
        #expect(!state.showsRecenter)
    }

    @Test func movingTheMapPausesFollowingUntilRecentered() {
        var state = NavigationCameraState()
        state.userMovedMap()
        #expect(!state.isFollowing)
        #expect(state.showsRecenter)
        state.userMovedMap()
        #expect(state.showsRecenter)
        state.recenter()
        #expect(state.isFollowing)
        #expect(!state.showsRecenter)
    }

    @Test func overviewReturnsToFollowingOnTap() {
        var state = NavigationCameraState()
        state.toggleOverview()
        #expect(state.isOverview)
        #expect(!state.showsRecenter)
        state.toggleOverview()
        #expect(state.isFollowing)
    }

    @Test func overviewReturnsToFollowingAfterInactivity() {
        var state = NavigationCameraState()
        state.userMovedMap()
        state.toggleOverview()
        let activity = state.overviewActivity
        state.overviewTimedOut(activity: activity)
        #expect(state.isFollowing)
    }

    @Test func movingTheMapInOverviewRestartsTheInactivityTimer() {
        var state = NavigationCameraState()
        state.toggleOverview()
        let first = state.overviewActivity
        state.userMovedMap()
        #expect(state.isOverview)
        #expect(state.overviewActivity != first)

        state.overviewTimedOut(activity: first)
        #expect(state.isOverview)
        state.overviewTimedOut(activity: state.overviewActivity)
        #expect(state.isFollowing)
    }

    @Test func aTimeoutOutsideOverviewDoesNothing() {
        var state = NavigationCameraState()
        state.userMovedMap()
        state.overviewTimedOut(activity: state.overviewActivity)
        #expect(state.showsRecenter)
    }
}
