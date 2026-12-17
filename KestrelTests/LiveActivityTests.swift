import Foundation
import NavKit
import RideActivity
import Testing
@testable import Kestrel

@MainActor
private final class FakeActivityHost: ActivityHosting {
    struct Update: Equatable {
        let id: String
        let state: RideActivityState
    }

    struct End: Equatable {
        let id: String
        let state: RideActivityState?
        let dismissal: ActivityDismissal
    }

    var areActivitiesEnabled = true
    var startError: ActivityStartError?
    var hosted: [HostedActivity] = []
    private(set) var starts: [RideActivityAttributes] = []
    private(set) var updates: [Update] = []
    private(set) var ends: [End] = []

    func activities() -> [HostedActivity] {
        hosted
    }

    func start(_ attributes: RideActivityAttributes, state: RideActivityState) throws(ActivityStartError) -> String {
        if let startError {
            throw startError
        }
        starts.append(attributes)
        let id = "activity-\(starts.count)"
        hosted.append(HostedActivity(id: id, attributes: attributes, state: state))
        return id
    }

    func update(_ id: String, state: RideActivityState) {
        updates.append(Update(id: id, state: state))
    }

    func end(_ id: String, state: RideActivityState?, dismissal: ActivityDismissal) {
        ends.append(End(id: id, state: state, dismissal: dismissal))
        hosted.removeAll { $0.id == id }
    }
}

@MainActor
private final class TestClock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

@MainActor
private struct Harness {
    let host = FakeActivityHost()
    let clock = TestClock()
    let controller: LiveActivityController
    let ride: RideActivityAttributes

    init() {
        let clock = clock
        controller = LiveActivityController(host: host, clock: { clock.now })
        ride = RideActivityAttributes(rideStartDate: clock.now, rideKind: .sortie)
    }

    func start(distance: Double = 0) {
        controller.rideStarted(ride, snapshot: snapshot(distance: distance))
    }

    func snapshot(distance: Double, topSpeed: Double? = nil, connected: Bool = true) -> LiveActivityController.RideSnapshot {
        LiveActivityController.RideSnapshot(isConnected: connected, distance: distance, topSpeed: topSpeed)
    }

    func navigation(
        distance: Double,
        maneuver: Int = 1,
        arrow: RideActivityArrow = .right,
        status: RideActivityState.Navigation.Status = .onRoute
    ) -> RideActivityState.Navigation {
        RideActivityState.Navigation(
            arrow: arrow,
            maneuverIndex: maneuver,
            distanceToManeuver: distance,
            street: "Baner Road",
            arrival: clock.now.addingTimeInterval(600),
            remainingDistance: 5_000,
            status: status
        )
    }
}

@Suite("Live Activity lifecycle")
@MainActor
struct LiveActivityLifecycleTests {
    @Test
    func carriesTheBikeNameAndFollowsARename() {
        let harness = Harness()
        harness.controller.bikeName = { "Test Bike" }
        harness.start()
        #expect(harness.controller.current?.bikeName == "Test Bike")

        harness.clock.advance(10)
        harness.controller.bikeRenamed("Second Name")
        #expect(harness.host.updates.last?.state.bikeName == "Second Name")
        #expect(harness.host.starts.count == 1)
    }

    @Test
    func startsOncePerRide() {
        let harness = Harness()
        harness.start()
        harness.start()
        harness.controller.rideStarted(harness.ride, snapshot: harness.snapshot(distance: 20))

        #expect(harness.host.starts == [harness.ride])
        #expect(harness.controller.activityID == "activity-1")
        #expect(harness.host.starts.count == 1)
    }

    @Test
    func aNewRideReplacesAnOldActivity() {
        let harness = Harness()
        harness.start()
        harness.clock.advance(60)
        let next = RideActivityAttributes(rideStartDate: harness.clock.now, rideKind: .auto)
        harness.controller.rideStarted(next, snapshot: harness.snapshot(distance: 0))

        #expect(harness.host.starts == [harness.ride, next])
        #expect(harness.host.ends.map(\.id) == ["activity-1"])
        #expect(harness.controller.activityID == "activity-2")
    }

    @Test
    func attachesToTheRunningRidesActivityAtRelaunch() {
        let harness = Harness()
        let existing = RideActivitySamples.riding(start: harness.ride.rideStartDate)
        harness.host.hosted = [HostedActivity(id: "earlier", attributes: harness.ride, state: existing)]

        harness.controller.reconcile(with: harness.ride)
        harness.start(distance: 500)

        #expect(harness.host.starts.isEmpty)
        #expect(harness.host.ends.isEmpty)
        #expect(harness.controller.activityID == "earlier")

        harness.clock.advance(1)
        harness.controller.rideUpdated(harness.snapshot(distance: 900))
        #expect(harness.host.updates.last?.id == "earlier")
    }

    @Test
    func endsOrphanedActivitiesAtLaunch() {
        let harness = Harness()
        let state = RideActivitySamples.riding(start: harness.ride.rideStartDate)
        harness.host.hosted = [
            HostedActivity(id: "a", attributes: harness.ride, state: state),
            HostedActivity(id: "b", attributes: RideActivityAttributes(rideStartDate: .distantPast, rideKind: .auto), state: nil)
        ]

        harness.controller.reconcile(with: nil)

        #expect(harness.host.ends.map(\.id) == ["a", "b"])
        #expect(harness.host.ends.allSatisfy { $0.dismissal == .immediate })
        #expect(harness.controller.activityID == nil)
    }

    @Test
    func switchesModeWhenNavigationStartsAndEnds() throws {
        let harness = Harness()
        harness.start()
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 900))

        let navigating = try #require(harness.host.updates.last?.state)
        #expect(navigating.mode == .navigating)
        #expect(navigating.navigation?.distanceToManeuver == 900)

        harness.clock.advance(10)
        harness.controller.navigationUpdated(nil)
        let riding = try #require(harness.host.updates.last?.state)
        #expect(riding.mode == .riding)
        #expect(riding.navigation == nil)
        #expect(harness.host.updates.count == 2)
    }

    @Test
    func endsWithTheSummaryPhase() throws {
        let harness = Harness()
        harness.start()
        harness.controller.navigationUpdated(harness.navigation(distance: 400))
        let summary = RideActivityState.Summary(distance: "10.3 km", duration: "32m 59s", rideID: UUID())
        harness.clock.advance(1979)
        harness.controller.rideEnded(summary: summary)

        let end = try #require(harness.host.ends.last)
        #expect(end.id == "activity-1")
        #expect(end.state?.summary == summary)
        #expect(end.state?.mode == .riding)
        #expect(end.state?.navigation == nil)
        #expect(end.dismissal == .after(harness.clock.now.addingTimeInterval(LiveActivityController.summaryVisibleDuration)))
        #expect(harness.controller.activityID == nil)
    }

    @Test
    func aDiscardedRideEndsAtOnce() {
        let harness = Harness()
        harness.start()
        harness.controller.rideEnded(summary: nil)

        #expect(harness.host.ends == [FakeActivityHost.End(id: "activity-1", state: nil, dismissal: .immediate)])
    }

    @Test
    func disabledAuthorisationDoesNothing() {
        let harness = Harness()
        harness.host.areActivitiesEnabled = false
        harness.start()
        harness.clock.advance(60)
        harness.controller.rideUpdated(harness.snapshot(distance: 2_000))
        harness.controller.navigationUpdated(harness.navigation(distance: 300))
        harness.controller.tick()
        harness.controller.rideEnded(summary: nil)

        #expect(harness.host.starts.isEmpty)
        #expect(harness.host.updates.isEmpty)
        #expect(harness.host.ends.isEmpty)
        #expect(harness.controller.problem == LiveActivityController.disabledReason)
    }

    @Test
    func aRideStartedInTheBackgroundGetsItsActivityWhenTheAppOpens() {
        let harness = Harness()
        harness.host.startError = .appInBackground
        harness.start()
        #expect(harness.controller.activityID == nil)
        #expect(harness.controller.problem == LiveActivityController.backgroundReason)

        harness.host.startError = nil
        harness.controller.appBecameActive()
        #expect(harness.host.starts == [harness.ride])
        #expect(harness.controller.problem == nil)
    }
}

@Suite("Live Activity update rules")
@MainActor
struct LiveActivityUpdateRuleTests {
    @Test
    func ridingStatsWaitThirtySecondsAndSkipWhenUnchanged() throws {
        let harness = Harness()
        harness.start()
        for second in 1...29 {
            harness.clock.advance(1)
            harness.controller.rideUpdated(harness.snapshot(distance: Double(second) * 10, topSpeed: 40))
            harness.controller.tick()
        }
        #expect(harness.host.updates.isEmpty)

        harness.clock.advance(1)
        harness.controller.tick()
        let update = try #require(harness.host.updates.last)
        #expect(harness.host.updates.count == 1)
        #expect(update.state.distance == 290)
        #expect(update.state.topSpeed == 40)

        harness.clock.advance(60)
        harness.controller.rideUpdated(harness.snapshot(distance: 290, topSpeed: 40))
        harness.controller.tick()
        #expect(harness.host.updates.count == 1)
    }

    @Test
    func connectionChangesAreSentPromptly() {
        let harness = Harness()
        harness.start()
        harness.clock.advance(ActivityUpdatePolicy.minimumInterval)
        harness.controller.rideUpdated(harness.snapshot(distance: 0, connected: false))

        #expect(harness.host.updates.last?.state.connection == "Disconnected")
    }

    @Test
    func distanceToTheTurnFollowsTheHundredAndTwentyFiveMetreSteps() {
        let harness = Harness()
        harness.start()
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 1_000))
        #expect(harness.host.updates.count == 1)

        var sent: [Double] = []
        for distance in stride(from: 995.0, through: 0, by: -5) {
            harness.clock.advance(10)
            harness.controller.navigationUpdated(harness.navigation(distance: distance))
            if let last = harness.host.updates.last?.state.navigation?.distanceToManeuver, last == distance {
                sent.append(distance)
            }
        }

        #expect(sent == [900, 800, 700, 600, 500, 400, 300, 200, 175, 150, 125, 100, 75, 50, 25, 0])
    }

    @Test
    func aNewManeuverIsSentWithoutWaitingForADistanceStep() {
        let harness = Harness()
        harness.start()
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 20, maneuver: 1))
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 1_500, maneuver: 2, arrow: .left))

        #expect(harness.host.updates.count == 2)
        #expect(harness.host.updates.last?.state.navigation?.maneuverIndex == 2)
    }

    @Test
    func routeStatusChangesAreSent() {
        let harness = Harness()
        harness.start()
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 600))
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 590, status: .rerouting))

        #expect(harness.host.updates.last?.state.navigation?.status == .rerouting)
    }

    @Test
    func burstsAreCoalescedIntoOneUpdateAfterTheMinimumInterval() throws {
        let harness = Harness()
        harness.start()
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 800, maneuver: 1))
        #expect(harness.host.updates.count == 1)

        for maneuver in 2...6 {
            harness.clock.advance(0.5)
            harness.controller.navigationUpdated(harness.navigation(distance: 800, maneuver: maneuver))
            harness.controller.tick()
        }
        #expect(harness.host.updates.count == 1)

        harness.clock.advance(ActivityUpdatePolicy.minimumInterval)
        harness.controller.tick()
        harness.controller.tick()
        let update = try #require(harness.host.updates.last)
        #expect(harness.host.updates.count == 2)
        #expect(update.state.navigation?.maneuverIndex == 6)
    }

    @Test
    func neverSendsFasterThanTheMinimumInterval() {
        let harness = Harness()
        harness.start()
        var sentAt: [Date] = []
        for step in 0..<200 {
            harness.clock.advance(0.25)
            harness.controller.navigationUpdated(harness.navigation(distance: 1_000, maneuver: step))
            harness.controller.tick()
            if harness.host.updates.count > sentAt.count {
                sentAt.append(harness.clock.now)
            }
        }
        let gaps = zip(sentAt.dropFirst(), sentAt).map { $0.timeIntervalSince($1) }
        #expect(!gaps.isEmpty)
        #expect(gaps.allSatisfy { $0 >= ActivityUpdatePolicy.minimumInterval })
    }

    @Test
    func aGuidanceEventSendsTheNextChangePromptly() {
        let harness = Harness()
        harness.start()
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 900))
        harness.clock.advance(10)
        harness.controller.guidanceEventOccurred()
        harness.controller.navigationUpdated(harness.navigation(distance: 860))

        #expect(harness.host.updates.last?.state.navigation?.distanceToManeuver == 860)
    }
}

@Suite("Live Activity end controls")
@MainActor
struct LiveActivityEndControlTests {
    @Test
    func endRideAsksFirstThenEndsAndSaves() {
        let harness = Harness()
        var ended: [Bool] = []
        harness.controller.endRide = { ended.append($0) }
        harness.start(distance: 5_000)

        harness.controller.handle(.requestEndRide)
        #expect(harness.host.updates.last?.state.pendingEnd == .ride)
        #expect(ended.isEmpty)

        harness.controller.handle(.endRide)
        #expect(ended == [true])
    }

    @Test
    func aShortRideOffersSaveOrDiscard() {
        let harness = Harness()
        var ended: [Bool] = []
        harness.controller.endRide = { ended.append($0) }
        harness.controller.isRideShort = { true }
        harness.start(distance: 40)

        harness.controller.handle(.requestEndRide)
        #expect(harness.host.updates.last?.state.pendingEnd == .shortRide)
        harness.controller.handle(.discardRide)
        #expect(ended == [false])
    }

    @Test
    func discardIsIgnoredForALongRide() {
        let harness = Harness()
        var ended: [Bool] = []
        harness.controller.endRide = { ended.append($0) }
        harness.start(distance: 5_000)
        harness.controller.handle(.discardRide)

        #expect(ended.isEmpty)
    }

    @Test
    func keepRidingAndTheTimeoutClearTheQuestion() {
        let harness = Harness()
        harness.start()
        harness.controller.handle(.requestEndRide)
        harness.controller.handle(.cancelEnd)
        #expect(harness.host.updates.last?.state.pendingEnd == nil)

        harness.controller.handle(.requestEndRide)
        harness.clock.advance(LiveActivityController.confirmationTimeout)
        harness.controller.tick()
        #expect(harness.host.updates.last?.state.pendingEnd == nil)
    }

    @Test
    func endNavigationEndsOnlyNavigationAndReturnsToRiding() {
        let harness = Harness()
        var navigationEnds = 0
        var rideEnds = 0
        harness.controller.endNavigation = { navigationEnds += 1 }
        harness.controller.endRide = { _ in rideEnds += 1 }
        harness.start()
        harness.clock.advance(10)
        harness.controller.navigationUpdated(harness.navigation(distance: 700))

        harness.controller.handle(.requestEndNavigation)
        #expect(harness.host.updates.last?.state.pendingEnd == .navigation)
        harness.controller.handle(.endNavigation)

        #expect(navigationEnds == 1)
        #expect(rideEnds == 0)
        #expect(harness.host.updates.last?.state.mode == .riding)
        #expect(harness.host.updates.last?.state.pendingEnd == nil)
        #expect(harness.controller.activityID != nil)
    }

    @Test
    func endNavigationDoesNothingWhileRidingWithoutARoute() {
        let harness = Harness()
        var navigationEnds = 0
        harness.controller.endNavigation = { navigationEnds += 1 }
        harness.start()
        harness.controller.handle(.requestEndNavigation)
        harness.controller.handle(.endNavigation)

        #expect(navigationEnds == 0)
        #expect(harness.host.updates.isEmpty)
    }

    @Test
    func actionsWithoutARideDoNothing() {
        let harness = Harness()
        var calls = 0
        harness.controller.endRide = { _ in calls += 1 }
        harness.controller.endNavigation = { calls += 1 }
        for action in RideActivityAction.allCases {
            harness.controller.handle(action)
        }

        #expect(calls == 0)
        #expect(harness.host.updates.isEmpty)
    }
}

@Suite("Live Activity intents", .serialized)
@MainActor
struct LiveActivityIntentTests {
    final class Recorder: RideActivityActionHandling {
        var actions: [RideActivityAction] = []

        func handle(_ action: RideActivityAction) {
            actions.append(action)
        }
    }

    @Test
    func intentsAreNoOpsWithoutARegisteredService() async throws {
        let registry = RideActivityRegistry.shared
        let previous = registry.handler
        registry.handler = nil
        defer { registry.handler = previous }

        for step in [RideEndStep.request, .save, .discard, .cancel] {
            _ = try await EndRideIntent(step).perform()
        }
        for step in [NavigationEndStep.request, .end, .cancel] {
            _ = try await EndNavigationIntent(step).perform()
        }
        #expect(registry.handler == nil)
    }

    @Test
    func intentsReachTheRegisteredService() async throws {
        let registry = RideActivityRegistry.shared
        let previous = registry.handler
        let recorder = Recorder()
        registry.handler = recorder
        defer { registry.handler = previous }

        _ = try await EndRideIntent(.request).perform()
        _ = try await EndRideIntent(.save).perform()
        _ = try await EndRideIntent(.discard).perform()
        _ = try await EndNavigationIntent(.end).perform()
        _ = try await EndNavigationIntent(.cancel).perform()

        #expect(recorder.actions == [.requestEndRide, .endRide, .discardRide, .endNavigation, .cancelEnd])
        #expect(!EndRideIntent.openAppWhenRun)
        #expect(!EndNavigationIntent.openAppWhenRun)
    }
}

@Suite("Live Activity content")
@MainActor
struct LiveActivityContentTests {
    @Test
    func contentStateStaysWithinTheSizeBudget() throws {
        let harness = Harness()
        harness.start(distance: 123_456)
        harness.clock.advance(10)
        var navigation = harness.navigation(distance: 99_999)
        navigation.street = String(repeating: "Very Long Street Name ", count: 20)
        harness.controller.navigationUpdated(RideActivityState.Navigation(
            arrow: .roundabout,
            maneuverIndex: 999,
            distanceToManeuver: 99_999,
            street: navigation.street,
            arrival: navigation.arrival,
            remainingDistance: 999_999,
            status: .rerouteFailed
        ))
        harness.controller.handle(.requestEndNavigation)

        let state = try #require(harness.controller.current)
        let size = try JSONEncoder().encode(state).count + JSONEncoder().encode(harness.ride).count
        #expect(size <= RideActivityState.encodedSizeBudget)
    }

    @Test
    func guidanceStateMapsToTheNavigatingContent() {
        let fixture = RouteFixtures.oneRightTurn
        let engine = GuidanceEngine(route: fixture.route, destination: fixture.destination.coordinate, routeProvider: FakeRouteProvider(.route))
        var state = engine.state
        let upcoming = UpcomingManeuver(maneuver: Maneuver(
            stepIndex: 2,
            type: .right,
            instruction: "Turn right onto Baner Road",
            streetName: "Baner Road",
            isRoundabout: true,
            coordinate: fixture.destination.coordinate,
            distanceAlongRoute: 300
        ), distance: 240)
        state.nextManeuver = upcoming

        let navigating = LiveActivityController.navigation(from: state, destinationName: "Pashan Lake")
        #expect(navigating.arrow == .roundabout)
        #expect(navigating.maneuverIndex == 2)
        #expect(navigating.distanceToManeuver == 240)
        #expect(navigating.street == "Baner Road")
        #expect(navigating.remainingDistance == state.remainingDistance)
        #expect(navigating.arrival == state.estimatedArrival)

        state.status = .arrived
        let arrived = LiveActivityController.navigation(from: state, destinationName: "Pashan Lake")
        #expect(arrived.arrow == .arrive)
        #expect(arrived.status == .arrived)
        #expect(arrived.street == "Pashan Lake")
    }

    @Test
    func theInAppBannerAndTheActivityShareOneArrowMapping() {
        for arrow in GuidanceArrow.allCases {
            #expect(GuidanceArrowSymbol.name(for: arrow) == RideActivityArrow(arrow).symbolName)
            #expect(RideActivityArrow(arrow).rawValue == arrow.rawValue)
        }
    }

    @Test
    func rideDeepLinkOpensTheRide() {
        let id = UUID()
        #expect(RideActivityLink.rideID(from: RideActivityLink.ride(id)) == id)
    }
}
