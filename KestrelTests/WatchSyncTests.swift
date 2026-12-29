import BikeKit
import Foundation
import NavKit
import RideActivity
import Testing
import WatchLink
@testable import Kestrel

private let start = Date(timeIntervalSince1970: 1_800_000_000)

@MainActor
final class FakeWatchSession: WatchSessionHosting {
    struct Sent {
        let message: WatchMessage
        let timeout: TimeInterval
        let completion: (WatchDelivery) -> Void
    }

    var status = WatchLinkStatus(isSupported: true, isPaired: true, isAppInstalled: true, isReachable: true)
    var onStatusChange: ((WatchLinkStatus) -> Void)?
    var onMessage: ((WatchMessage) -> Void)?
    private(set) var contexts: [WatchState] = []
    private(set) var sent: [Sent] = []
    private(set) var activations = 0

    func activate() {
        activations += 1
    }

    func updateContext(_ message: WatchMessage) -> WatchDelivery {
        if case .state(let state) = message {
            contexts.append(state)
        }
        return .handedToSystem
    }

    func send(_ message: WatchMessage, timeout: TimeInterval, completion: @escaping (WatchDelivery) -> Void) {
        guard status.isReachable else {
            completion(.notReachable)
            return
        }
        sent.append(Sent(message: message, timeout: timeout, completion: completion))
    }

    var sentStates: [WatchState] {
        sent.compactMap { if case .state(let state) = $0.message { state } else { nil } }
    }

    var sentCues: [WatchCueMessage] {
        sent.compactMap { if case .cue(let cue) = $0.message { cue } else { nil } }
    }

    func setReachable(_ isReachable: Bool) {
        status.isReachable = isReachable
        onStatusChange?(status)
    }
}

private func maneuver(_ type: ManeuverType, at latitude: Double, isRoundabout: Bool = false) -> Maneuver {
    Maneuver(
        stepIndex: Int(latitude * 100),
        type: type,
        instruction: "",
        streetName: "Ridge Road",
        isRoundabout: isRoundabout,
        coordinate: GeoCoordinate(latitude: latitude, longitude: 0),
        distanceAlongRoute: 1000
    )
}

private func telemetry(speed: Int = 40, rpm: Int = 5_000, gear: BikeGear? = .engaged(3)) -> BikeStatus {
    BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: speed, rpm: rpm, gear: gear))
}

private func navigation(_ arrow: RideActivityArrow = .left, distance: Double = 500, id: Int = 1) -> WatchState.Navigation {
    WatchState.Navigation(
        arrow: arrow, maneuverID: id, distanceToManeuver: distance, street: "Ridge Road",
        instruction: nil, arrival: start.addingTimeInterval(600), remainingDistance: 4_000, status: .onRoute
    )
}

@MainActor
@Suite("Watch sync")
struct WatchSyncServiceTests {
    let host = FakeWatchSession()
    let defaults: UserDefaults
    let service: WatchSyncService

    init() {
        let suite = "kestrel.tests.watch.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        service = WatchSyncService(host: host, defaults: defaults, clock: { start })
    }

    private func riding(_ bike: BikeStatus = telemetry()) -> WatchSyncService.Inputs {
        WatchSyncService.Inputs(rideStart: start, navigationStart: nil, bike: bike, navigation: nil)
    }

    // MARK: Derived state

    @Test func derivesEachMode() {
        let idle = service.state(for: WatchSyncService.Inputs(rideStart: nil, navigationStart: nil, bike: .disconnected, navigation: nil))
        #expect(idle.mode == .idle)
        #expect(idle.speedKmh == nil)

        let ride = service.state(for: riding())
        #expect(ride.mode == .riding)
        #expect(ride.rideStart == start)
        #expect(ride.speedKmh == 40)
        #expect(ride.gear == 3)
        #expect(ride.rpm == 5_000)
        #expect(ride.bike == .connected)

        let navigating = service.state(for: WatchSyncService.Inputs(rideStart: nil, navigationStart: start, bike: telemetry(), navigation: navigation()))
        #expect(navigating.mode == .navigating)
        #expect(navigating.rideStart == start)
        #expect(navigating.navigation == navigation())
    }

    @Test func aRideThatEndsBecomesEnded() {
        service.update(riding(), at: start)
        service.update(WatchSyncService.Inputs(rideStart: nil, navigationStart: nil, bike: telemetry(), navigation: nil), at: start.addingTimeInterval(1))
        #expect(service.current.mode == .ended)
        #expect(service.current.rideStart == start)
        #expect(host.contexts.map(\.mode) == [.riding, .ended])
    }

    @Test func theThemeReachesTheWatchWithAndWithoutRides() {
        service.update(riding(), at: start)
        #expect(service.current.theme == .red)
        defaults.set(Theme.slate.rawValue, forKey: SettingsKeys.colorTheme)
        service.update(riding(), at: start.addingTimeInterval(1))
        #expect(host.contexts.map(\.theme) == [.red, .slate])
        defaults.set(false, forKey: SettingsKeys.watchSendsRides)
        #expect(service.state(for: riding()).theme == .slate)
    }

    @Test func theTypefaceReachesTheWatchWithAndWithoutRides() {
        service.update(riding(), at: start)
        defaults.set(DisplayTypeface.panchang.rawValue, forKey: SettingsKeys.displayTypeface)
        service.update(riding(), at: start.addingTimeInterval(1))
        #expect(host.contexts.map(\.typeface) == [.system, .panchang])
        defaults.set(false, forKey: SettingsKeys.watchSendsRides)
        #expect(service.state(for: riding()).typeface == .panchang)
    }

    @Test func gearIsUnknownOrNeutral() {
        #expect(service.state(for: riding(telemetry(gear: nil))).gear == nil)
        #expect(service.state(for: riding(telemetry(gear: .neutral))).gear == WatchState.neutralGear)
        let disconnected = service.state(for: riding(.disconnected))
        #expect(disconnected.bike == .disconnected)
        #expect(disconnected.speedKmh == nil)
        #expect(disconnected.rpm == nil)
    }

    @Test func sendingRidesOffKeepsTheWatchIdle() {
        defaults.set(false, forKey: SettingsKeys.watchSendsRides)
        #expect(service.state(for: riding()).mode == .idle)
    }

    @Test func theHapticSettingTravelsWithTheState() {
        defaults.set(false, forKey: SettingsKeys.watchHapticCues)
        #expect(!service.state(for: riding()).cuesEnabled)
    }

    // MARK: Update rules

    @Test func modeAndConnectionChangesUpdateTheStoredContext() {
        service.update(riding(), at: start)
        service.update(riding(telemetry(speed: 41)), at: start.addingTimeInterval(1))
        #expect(host.contexts.count == 1)
        service.update(riding(.disconnected), at: start.addingTimeInterval(2))
        #expect(host.contexts.count == 2)
        #expect(host.contexts.last?.bike == .disconnected)
    }

    @Test func liveUpdatesAreCoalescedToTwicePerSecond() {
        for tenth in 0..<20 {
            let now = start.addingTimeInterval(Double(tenth) / 10)
            service.update(riding(telemetry(speed: 40 + tenth)), at: now)
        }
        let states = host.sentStates
        #expect(states.count <= 5)
        for pair in zip(states, states.dropFirst()) {
            #expect(pair.1.sentAt.timeIntervalSince(pair.0.sentAt) >= WatchSyncService.liveInterval - 0.0001)
        }
        #expect(service.pendingLive?.speedKmh == 59)
        service.flush(at: start.addingTimeInterval(2.5))
        #expect(host.sentStates.last?.speedKmh == 59)
        #expect(service.pendingLive == nil)
    }

    @Test func aBurstSendsOnlyTheLatestValue() {
        service.update(riding(telemetry(speed: 40)), at: start)
        service.update(riding(telemetry(speed: 41)), at: start.addingTimeInterval(0.1))
        service.update(riding(telemetry(speed: 42)), at: start.addingTimeInterval(0.2))
        service.update(riding(telemetry(speed: 43)), at: start.addingTimeInterval(0.3))
        service.flush(at: start.addingTimeInterval(0.6))
        #expect(host.sentStates.map(\.speedKmh) == [40, 43])
    }

    @Test func nothingIsQueuedWhileUnreachable() {
        host.setReachable(false)
        service.update(riding(), at: start)
        service.update(riding(telemetry(speed: 50)), at: start.addingTimeInterval(1))
        #expect(host.sent.isEmpty)
        #expect(service.pendingLive == nil)
        #expect(host.contexts.count == 1)
        host.setReachable(true)
        #expect(host.sentStates.map(\.speedKmh) == [50])
    }

    // MARK: Cues

    @Test func cuesAreNotSentWhenUnreachable() {
        service.update(riding(), at: start)
        host.setReachable(false)
        service.send(.arrived, at: start)
        #expect(host.sentCues.isEmpty)
        #expect(service.lastCue?.result == .notReachable)
    }

    @Test func aCueNotAnsweredInTimeIsReportedAndNotRetried() {
        service.update(riding(), at: start)
        service.send(.turnNow(.left), at: start)
        #expect(host.sent.last?.timeout == WatchSyncService.cueTimeout)
        #expect(WatchSyncService.cueTimeout <= WatchCueMessage.maxAge)
        host.sent.last?.completion(.timedOut)
        #expect(service.lastCue?.result == .timedOut)
        #expect(host.sentCues.count == 1)
    }

    @Test func noCuesWhenTheSettingIsOffOrNoRide() {
        service.send(.turnNow(.left), at: start)
        #expect(host.sentCues.isEmpty)
        service.update(riding(), at: start)
        defaults.set(false, forKey: SettingsKeys.watchHapticCues)
        service.send(.turnNow(.left), at: start)
        #expect(host.sentCues.isEmpty)
        service.send(.turnNow(.left), isTest: true, at: start)
        #expect(host.sentCues.count == 1)
        #expect(host.sentCues.first?.isTest == true)
    }

    @Test func theBikeDroppingMidRideSendsTheDisconnectCueWithItsCause() {
        service.update(riding(), at: start)
        service.update(riding(.disconnected), disconnectCause: { ("Disconnected by the bike: link lost", false) }, at: start.addingTimeInterval(1))
        #expect(host.sentCues.map(\.cue) == [.disconnected])
        #expect(host.sentCues.first?.cause == "Disconnected by the bike: link lost")
    }

    @Test func noDisconnectCueWithoutARideOrWhenTheRiderEndedIt() {
        service.update(WatchSyncService.Inputs(rideStart: nil, navigationStart: nil, bike: telemetry(), navigation: nil), at: start)
        service.update(WatchSyncService.Inputs(rideStart: nil, navigationStart: nil, bike: .disconnected, navigation: nil), at: start.addingTimeInterval(1))
        #expect(host.sentCues.isEmpty)
        service.update(riding(telemetry()), at: start.addingTimeInterval(2))
        service.update(riding(.disconnected), disconnectCause: { ("Disconnected by you", true) }, at: start.addingTimeInterval(3))
        #expect(host.sentCues.isEmpty)
    }

    @Test func guidanceEventsBecomeCuesOnlyWhileNavigating() {
        service.update(riding(), at: start)
        service.handle(.arrived, at: start)
        #expect(host.sentCues.isEmpty)
        service.update(WatchSyncService.Inputs(rideStart: start, navigationStart: start, bike: telemetry(), navigation: navigation()), at: start.addingTimeInterval(1))
        service.handle(.maneuverNow(maneuver(.right, at: 0.1)), at: start.addingTimeInterval(1))
        service.handle(.offRoute, at: start.addingTimeInterval(2))
        service.handle(.arrived, at: start.addingTimeInterval(3))
        #expect(host.sentCues.map(\.cue) == [.turnNow(.right), .offRoute, .arrived])
    }

    // MARK: Developer and commands

    @Test func aTestStateHoldsUntilResumed() {
        service.update(riding(), at: start)
        let test = WatchStateSamples.arrow(.uTurn, distance: 50, relativeTo: start)
        service.sendTest(test, at: start.addingTimeInterval(1))
        service.update(riding(telemetry(speed: 70)), at: start.addingTimeInterval(2))
        #expect(host.sentStates.last?.navigation?.arrow == .uTurn)
        service.resumeLiveState(at: start.addingTimeInterval(3))
        #expect(service.overrideState == nil)
        #expect(host.sentStates.last?.mode == .riding)
    }

    @Test func aLateAnswerKeepsTheNewerRecord() {
        service.update(riding(), at: start)
        service.sendTest(WatchStateSamples.arrow(.left, distance: 300, relativeTo: start), at: start.addingTimeInterval(1))
        host.sent.last?.completion(.delivered)
        host.sent.first?.completion(.timedOut)
        #expect(service.lastSent?.title.hasPrefix("Test state") == true)
        #expect(service.lastSent?.result == .delivered)
    }

    @Test func theRepeatCommandIsRouted() {
        var repeats = 0
        service.repeatInstruction = { repeats += 1 }
        host.onMessage?(.command(WatchCommandMessage(command: .repeatInstruction, sentAt: start)))
        #expect(repeats == 1)
        #expect(service.lastCommand?.title == "Repeat instruction")
    }

    @Test func linkFactsReadAsPlainText() {
        #expect(WatchLinkStatus.unsupported.pairedText == "Not supported")
        let notPaired = WatchLinkStatus(isSupported: true, isPaired: false, isAppInstalled: true, isReachable: true)
        #expect(notPaired.pairedText == "Not paired")
        #expect(notPaired.installedText == "Not installed")
        #expect(notPaired.reachableText == "Not reachable")
        let ready = WatchLinkStatus(isSupported: true, isPaired: true, isAppInstalled: true, isReachable: true)
        #expect([ready.pairedText, ready.installedText, ready.reachableText] == ["Paired", "Installed", "Reachable"])
    }
}

@Suite("Watch cue generator")
struct WatchCueGeneratorTests {
    private func next(_ maneuver: Maneuver, _ distance: Double) -> UpcomingManeuver {
        UpcomingManeuver(maneuver: maneuver, distance: distance)
    }

    @Test func approachingFiresOnceAtThreeHundredMetres() {
        var generator = WatchCueGenerator()
        let turn = maneuver(.left, at: 0.1)
        #expect(generator.approaching(next(turn, 450), status: .onRoute, nowDistance: 15) == nil)
        #expect(generator.approaching(next(turn, 300), status: .onRoute, nowDistance: 15) == .approachingTurn(.left))
        #expect(generator.approaching(next(turn, 250), status: .onRoute, nowDistance: 15) == nil)
        #expect(generator.approaching(next(turn, 100), status: .onRoute, nowDistance: 15) == nil)
    }

    @Test func aShortStepFiresAsSoonAsItsTurnIsNext() {
        var generator = WatchCueGenerator()
        #expect(generator.approaching(next(maneuver(.right, at: 0.2), 120), status: .onRoute, nowDistance: 15) == .approachingTurn(.right))
    }

    @Test func aStepInsideTheTurnDistanceSkipsStraightToTheTurnCue() {
        var generator = WatchCueGenerator()
        let turn = maneuver(.right, at: 0.3)
        #expect(generator.approaching(next(turn, 10), status: .onRoute, nowDistance: 15) == nil)
        #expect(generator.approaching(next(turn, 5), status: .onRoute, nowDistance: 15) == nil)
        #expect(generator.handle(.maneuverNow(turn)) == .turnNow(.right))
    }

    @Test func noApproachingCueOffRoute() {
        var generator = WatchCueGenerator()
        #expect(generator.approaching(next(maneuver(.left, at: 0.4), 200), status: .offRoute, nowDistance: 15) == nil)
        #expect(generator.approaching(next(maneuver(.left, at: 0.4), 200), status: .rerouting, nowDistance: 15) == nil)
    }

    @Test func directionFollowsTheArrowFamily() {
        var generator = WatchCueGenerator()
        #expect(generator.handle(.maneuverNow(maneuver(.slightLeft, at: 1))) == .turnNow(.left))
        #expect(generator.handle(.maneuverNow(maneuver(.sharpLeft, at: 2))) == .turnNow(.left))
        #expect(generator.handle(.maneuverNow(maneuver(.slightRight, at: 3))) == .turnNow(.right))
        #expect(generator.handle(.maneuverNow(maneuver(.sharpRight, at: 4))) == .turnNow(.right))
        #expect(generator.handle(.maneuverNow(maneuver(.uTurn, at: 5))) == .turnNow(.neutral))
        #expect(generator.handle(.maneuverNow(maneuver(.continue, at: 6))) == .turnNow(.neutral))
        #expect(generator.handle(.maneuverNow(maneuver(.right, at: 7, isRoundabout: true))) == .turnNow(.neutral))
    }

    @Test func turnNowFiresOnceAndNotForArrival() {
        var generator = WatchCueGenerator()
        let turn = maneuver(.left, at: 0.5)
        #expect(generator.handle(.maneuverNow(turn)) == .turnNow(.left))
        #expect(generator.handle(.maneuverNow(turn)) == nil)
        #expect(generator.approaching(next(turn, 200), status: .onRoute, nowDistance: 15) == nil)
        #expect(generator.handle(.maneuverNow(maneuver(.arrive, at: 0.6))) == nil)
        #expect(generator.handle(.arrived) == .arrived)
        #expect(generator.handle(.offRoute) == .offRoute)
        #expect(generator.handle(.rerouting) == nil)
    }

    @Test func theSameTurnAfterARerouteDoesNotFireAgain() {
        var generator = WatchCueGenerator()
        var turn = maneuver(.left, at: 0.7)
        #expect(generator.approaching(next(turn, 280), status: .onRoute, nowDistance: 15) == .approachingTurn(.left))
        turn.stepIndex = 99
        #expect(generator.approaching(next(turn, 260), status: .onRoute, nowDistance: 15) == nil)
    }

    @Test func disconnectRules() {
        let generator = WatchCueGenerator()
        #expect(generator.linkChanged(from: .connected, to: .disconnected, isRideActive: true, isEndedByOwner: false) == .disconnected)
        #expect(generator.linkChanged(from: .connected, to: .disconnected, isRideActive: false, isEndedByOwner: false) == nil)
        #expect(generator.linkChanged(from: .connected, to: .disconnected, isRideActive: true, isEndedByOwner: true) == nil)
        #expect(generator.linkChanged(from: .connecting, to: .disconnected, isRideActive: true, isEndedByOwner: false) == nil)
        #expect(generator.linkChanged(from: nil, to: .disconnected, isRideActive: true, isEndedByOwner: false) == nil)
    }
}

@MainActor
@Suite("Repeat instruction")
struct RepeatInstructionTests {
    let synthesizer = FakeSynthesizer()
    let defaults: UserDefaults

    init() {
        let suite = "kestrel.tests.repeat.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    private func state(status: RouteStatus = .onRoute) -> GuidanceState {
        let fixture = RouteFixtures.oneRightTurn
        let engine = GuidanceEngine(route: fixture.route, destination: fixture.destination.coordinate, routeProvider: FakeRouteProvider(.route))
        var state = engine.state
        state.status = status
        state.nextManeuver = UpcomingManeuver(maneuver: maneuver(.left, at: 0.1), distance: 300)
        return state
    }

    private func guide() -> VoiceGuide {
        VoiceGuide(synthesizer: synthesizer, defaults: defaults, locale: Locale(identifier: "en_GB"))
    }

    @Test func speaksTheNextInstructionAgain() {
        guide().repeatInstruction(for: state())
        #expect(synthesizer.spoken == ["In 300 metres, turn left onto Ridge Road"])
    }

    @Test func honoursTheSessionMute() {
        let voice = guide()
        voice.isMuted = true
        voice.repeatInstruction(for: state())
        #expect(synthesizer.spoken.isEmpty)
    }

    @Test func honoursTheVoiceSetting() {
        defaults.set(false, forKey: SettingsKeys.voiceGuidance)
        guide().repeatInstruction(for: state())
        #expect(synthesizer.spoken.isEmpty)
    }

    @Test func saysNothingWithoutANextManeuverOrAfterArrival() {
        let voice = guide()
        voice.repeatInstruction(for: nil)
        voice.repeatInstruction(for: state(status: .arrived))
        #expect(synthesizer.spoken.isEmpty)
    }

    @Test func theWatchCommandReachesTheVoice() {
        let host = FakeWatchSession()
        let service = WatchSyncService(host: host, defaults: defaults, clock: { start })
        let voice = guide()
        let guidance = state()
        service.repeatInstruction = { voice.repeatInstruction(for: guidance) }
        host.onMessage?(.command(WatchCommandMessage(command: .repeatInstruction, sentAt: start)))
        #expect(synthesizer.spoken == ["In 300 metres, turn left onto Ridge Road"])
    }
}

@Suite("Watch navigation content")
struct WatchNavigationContentTests {
    @MainActor
    @Test func mirrorsTheLiveActivityAndAddsTheSpokenSentence() {
        let fixture = RouteFixtures.oneRightTurn
        let engine = GuidanceEngine(route: fixture.route, destination: fixture.destination.coordinate, routeProvider: FakeRouteProvider(.route))
        var state = engine.state
        state.nextManeuver = UpcomingManeuver(maneuver: maneuver(.sharpRight, at: 0.1), distance: 240)
        let watch = WatchSyncService.navigation(from: state, destinationName: "Destination")
        let activity = LiveActivityController.navigation(from: state, destinationName: "Destination")
        #expect(watch.arrow == activity.arrow)
        #expect(watch.maneuverID == activity.maneuverIndex)
        #expect(watch.street == activity.street)
        #expect(watch.status == .onRoute)
        #expect(watch.instruction?.hasPrefix("In 250 metres, turn sharp right") == true)

        state.status = .arrived
        let arrived = WatchSyncService.navigation(from: state, destinationName: "Destination")
        #expect(arrived.status == .arrived)
        #expect(arrived.instruction == nil)
    }
}
