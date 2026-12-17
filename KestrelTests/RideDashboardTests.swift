import BikeKit
import BikeProtocol
import NavKit
import RideActivity
import SwiftUI
import Testing
import UIKit
@testable import Kestrel

private final class FakeIdleTimer: IdleTimerControlling {
    var isIdleTimerDisabled = false
}

@MainActor
@Suite struct OrientationPolicyTests {
    @Test func onlyTheRideScreenDuringARideRotates() {
        #expect(OrientationPolicy.mask(isRideScreenPresented: true, isRideActive: true) == .allButUpsideDown)
        #expect(OrientationPolicy.mask(isRideScreenPresented: true, isRideActive: false) == .portrait)
        #expect(OrientationPolicy.mask(isRideScreenPresented: false, isRideActive: true) == .portrait)
        #expect(OrientationPolicy.mask(isRideScreenPresented: false, isRideActive: false) == .portrait)
    }

    @Test func liftingTheLockLetsEveryScreenRotate() {
        #expect(!OrientationPolicy.isPortraitLockLifted)
        #expect(OrientationPolicy.mask(isRideScreenPresented: false, isRideActive: false, isPortraitLockLifted: true) == .allButUpsideDown)
    }

    @Test func scenesAreUpdatedOnlyWhenTheMaskChanges() {
        var applied: [UIInterfaceOrientationMask] = []
        let policy = OrientationPolicy { applied.append($0) }
        #expect(policy.mask == .portrait)
        policy.update(isRideScreenPresented: false, isRideActive: true)
        policy.update(isRideScreenPresented: true, isRideActive: true)
        policy.update(isRideScreenPresented: true, isRideActive: true)
        #expect(policy.mask == .allButUpsideDown)
        policy.update(isRideScreenPresented: false, isRideActive: false)
        #expect(applied == [.allButUpsideDown, .portrait])
    }
}

@Suite struct DashboardControlsTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    private func later(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    @Test func aTapShowsTheControlsUntilTheTimeout() {
        var controls = DashboardControls()
        #expect(!controls.isVisible)
        controls.dashboardTapped(at: start)
        #expect(controls.isVisible)
        #expect(controls.hidesAt == later(5))
        controls.advance(to: later(4.9))
        #expect(controls.isVisible)
        controls.advance(to: later(5))
        #expect(!controls.isVisible)
        #expect(controls.hidesAt == nil)
    }

    @Test func aSecondTapOutsideHidesThem() {
        var controls = DashboardControls()
        controls.dashboardTapped(at: start)
        controls.dashboardTapped(at: later(1))
        #expect(controls == DashboardControls())
    }

    @Test func aTouchHoldsThemAndRestartsTheTimeout() {
        var controls = DashboardControls()
        controls.dashboardTapped(at: start)
        controls.touchBegan()
        controls.advance(to: later(60))
        #expect(controls.isVisible)
        controls.touchEnded(at: later(60))
        #expect(controls.hidesAt == later(65))
        controls.advance(to: later(65))
        #expect(!controls.isVisible)
    }

    @Test func theEndRidePanelWaitsForAnAnswer() {
        var controls = DashboardControls()
        controls.dashboardTapped(at: start)
        controls.touchBegan()
        controls.confirmEnd()
        controls.touchEnded(at: later(2))
        controls.advance(to: later(600))
        #expect(controls.isVisible)
        #expect(controls.isConfirmingEnd)
        controls.keepRiding()
        #expect(controls == DashboardControls())
    }

    @Test func touchesWithoutControlsDoNothing() {
        var controls = DashboardControls()
        controls.touchBegan()
        controls.touchEnded(at: start)
        controls.advance(to: later(10))
        #expect(controls == DashboardControls())
    }
}

@MainActor
@Suite struct DashboardPaceAndAwakeTests {
    @Test func onlyAHotPhoneSlowsTheUpdates() {
        for state in [ProcessInfo.ThermalState.nominal, .fair] {
            let pace = DashboardPace(thermalState: state, isLowPowerModeEnabled: false)
            #expect(!pace.isSlowed)
            #expect(pace.animatesValues)
        }
        for state in [ProcessInfo.ThermalState.serious, .critical] {
            let pace = DashboardPace(thermalState: state, isLowPowerModeEnabled: false)
            #expect(pace.isSlowed)
            #expect(!pace.animatesValues)
        }
        #expect(DashboardPace.slowedRefreshInterval == 0.5)
    }

    @Test func lowPowerModeOnlyTurnsAnimationsOff() {
        let pace = DashboardPace(thermalState: .nominal, isLowPowerModeEnabled: true)
        #expect(!pace.isSlowed)
        #expect(!pace.animatesValues)
    }

    @Test func theScreenStaysOnOnlyForAnActiveRideOnTheDashboard() {
        #expect(DashboardAwakeRule.shouldHold(isDashboardPresented: true, isRideActive: true, scenePhase: .active))
        #expect(!DashboardAwakeRule.shouldHold(isDashboardPresented: false, isRideActive: true, scenePhase: .active))
        #expect(!DashboardAwakeRule.shouldHold(isDashboardPresented: true, isRideActive: false, scenePhase: .active))
        #expect(!DashboardAwakeRule.shouldHold(isDashboardPresented: true, isRideActive: true, scenePhase: .inactive))
        #expect(!DashboardAwakeRule.shouldHold(isDashboardPresented: true, isRideActive: true, scenePhase: .background))
    }

    @Test func theIdleTimerGoesBackToHowItWas() {
        let timer = FakeIdleTimer()
        let hold = ScreenAwakeHold(idleTimer: timer)
        hold.update(holding: true)
        #expect(timer.isIdleTimerDisabled)
        hold.update(holding: false)
        #expect(!timer.isIdleTimerDisabled)

        // Navigation already keeps the screen on: the dashboard must not end that.
        timer.isIdleTimerDisabled = true
        hold.update(holding: true)
        hold.update(holding: false)
        #expect(timer.isIdleTimerDisabled)
    }

    @Test func theDashboardKeepsItsHoldWhenNavigationEnds() {
        let timer = FakeIdleTimer()
        timer.isIdleTimerDisabled = true
        let hold = ScreenAwakeHold(idleTimer: timer)
        hold.reclaim()
        #expect(!hold.isHolding)
        hold.update(holding: true)
        timer.isIdleTimerDisabled = false
        hold.reclaim()
        #expect(timer.isIdleTimerDisabled)
        hold.update(holding: false)
        #expect(!timer.isIdleTimerDisabled)
    }
}

@MainActor
@Suite struct RideDashboardContentTests {
    private let now = Date(timeIntervalSinceReferenceDate: 10_000)

    private var telemetry: BikeTelemetry {
        BikeTelemetry(speedKmh: 74, rpm: 6_400, gear: .engaged(3), fuelBars: 6, fuelReadAt: now, ridingMode: .sport)
    }

    private func guidance(_ status: RouteStatus, next: UpcomingManeuver? = nil) -> GuidanceState {
        GuidanceState(
            routeID: UUID(),
            status: status,
            snappedCoordinate: nil,
            distanceAlongRoute: 0,
            remainingDistance: 8_100,
            remainingTime: 900,
            estimatedArrival: now.addingTimeInterval(900),
            currentStepIndex: 0,
            nextManeuver: next,
            followingManeuver: nil,
            distanceFromRoute: nil,
            speed: nil,
            rerouteFailures: 0
        )
    }

    private func content(
        _ status: BikeStatus,
        connection: BikeConnectionManagerState? = nil,
        lastKnown: LastKnownBike? = nil,
        guidance: GuidanceState? = nil,
        isNavigating: Bool = false,
        isArrivalShown: Bool = true
    ) -> RideDashboardContent {
        RideDashboardContent(
            ride: RideRecordingService.ActiveRide(kind: .sortie, startedAt: now.addingTimeInterval(-60), distanceMetres: 420),
            status: status,
            connection: connection,
            lastKnown: lastKnown,
            guidance: guidance,
            destinationName: "Home",
            isNavigating: isNavigating,
            isArrivalShown: isArrivalShown,
            now: now
        )
    }

    @Test func liveShowsTheBikesValues() {
        let content = content(BikeStatus(connection: .connected, telemetry: telemetry), connection: .live)
        #expect(content.bike == .live)
        #expect(content.statusText == "Connected")
        #expect(content.speedKmh == 74)
        #expect(content.gearText == "3")
        #expect(content.ridingMode == .sport)
        #expect(content.fuel == FuelReading(bars: 6, readAt: now, source: .live))
        #expect(content.turn == nil)
        #expect(content.heartRate == nil)
        #expect(content.rideTitle == "Sortie")
        #expect(content.summary(now: now).hasPrefix("74 kilometres per hour, gear 3, "))
    }

    @Test func noDataShowsNothingButTheConnection() {
        for state in [BikeConnectionManagerState.live, .startingStream, .connectedNoData] {
            let content = content(BikeStatus(connection: .connected), connection: state, lastKnown: LastKnownBike(fuelBars: 4, seenAt: now))
            #expect(content.bike == .noData)
            #expect(content.statusText == "Connected")
            #expect(content.speedKmh == nil)
            #expect(content.gearText == "—")
            #expect(content.fuel.litCount == nil)
            #expect(content.distanceMetres == 420)
        }
    }

    @Test func aBikeThatIsOffOrGoneShowsTheLastFuel() {
        let known = LastKnownBike(fuelBars: 4, fuelReadAt: now.addingTimeInterval(-720), seenAt: now)
        let off = content(.disconnected, connection: .bikeOff(since: now, cause: "", isIgnitionOff: true), lastKnown: known)
        #expect(off.bike == .bikeOff)
        let lost = content(.disconnected, connection: .bikeOff(since: now, cause: "", isIgnitionOff: false), lastKnown: known)
        #expect(lost.bike == .disconnected)
        for content in [off, lost] {
            #expect(content.statusText == "Disconnected")
            #expect(!content.isConnected)
            #expect(content.speedKmh == nil)
            #expect(content.ridingMode == nil)
            #expect(content.fuel == FuelReading(bars: 4, readAt: now.addingTimeInterval(-720), source: .lastKnown))
        }
        #expect(content(.disconnected).bike == .disconnected)
        #expect(content(.disconnected, connection: .waitingForBike).bike == .disconnected)
    }

    @Test func connectingIsItsOwnStatus() {
        for state in [BikeConnectionManagerState.linking, .discovering, .enablingNotify] {
            #expect(content(BikeStatus(connection: .connecting), connection: state).statusText == "Connecting")
        }
        #expect(content(BikeStatus(connection: .connecting), connection: .demoData).bike == .connecting)
    }

    @Test func oneBarIsLowFuel() {
        var low = telemetry
        low.fuelBars = 1
        #expect(content(BikeStatus(connection: .connected, telemetry: low)).isLowFuel)
        #expect(!content(BikeStatus(connection: .connected, telemetry: telemetry)).isLowFuel)
    }

    @Test func navigatingShowsTheTurnAlsoWithoutTheBike() {
        let maneuver = Maneuver(
            stepIndex: 0,
            type: .right,
            instruction: "Turn right",
            streetName: "Riverside Avenue",
            coordinate: GeoCoordinate(latitude: 0, longitude: 0),
            distanceAlongRoute: 304
        )
        let state = guidance(.onRoute, next: UpcomingManeuver(maneuver: maneuver, distance: 304))
        for status in [BikeStatus(connection: .connected, telemetry: telemetry), .disconnected] {
            let content = content(status, guidance: state, isNavigating: true)
            #expect(content.rideDetail == "Navigating to Home")
            guard case .maneuver(_, let value, let unit, let street, _, _) = content.turn else {
                Issue.record("Expected the next turn")
                continue
            }
            #expect(value == "300")
            #expect(unit == "m")
            #expect(street == "Riverside Avenue")
        }
    }

    @Test func guidanceProblemsShowTheirTitle() {
        guard case .status("Rerouting", let arrival) = content(.disconnected, guidance: guidance(.rerouting), isNavigating: true).turn else {
            Issue.record("Expected Rerouting")
            return
        }
        #expect(arrival != nil)
        #expect(content(.disconnected, guidance: guidance(.rerouteFailed), isNavigating: true).turn == .status(title: "Reroute failed", arrival: nil))
        guard case .status("Off route", _) = content(.disconnected, guidance: guidance(.offRoute), isNavigating: true).turn else {
            Issue.record("Expected Off route")
            return
        }
    }

    @Test func arrivalGivesWayToTheGear() {
        #expect(content(.disconnected, guidance: guidance(.arrived), isNavigating: true).turn == .arrived)
        let later = content(.disconnected, guidance: guidance(.arrived), isNavigating: true, isArrivalShown: false)
        #expect(later.turn == nil)
        #expect(later.rideDetail.hasPrefix("Recording since"))
        #expect(RideDashboardContent.arrivedDuration == 30)
    }
}

@MainActor
@Suite struct RideDashboardLayoutTests {
    @Test func sizesMatchTheDesignOnBothPhones() {
        let small = RideDashboardLayout(safeSize: CGSize(width: 667, height: 375), bottomInset: 0)
        let large = RideDashboardLayout(safeSize: CGSize(width: 832, height: 419), bottomInset: 21)
        #expect(small.gridWidth == 635)
        #expect(large.gridWidth == 800)
        #expect(LandscapeTokens.rideHero(speedKmh: 74, gridWidth: small.gridWidth) == 84)
        #expect(LandscapeTokens.rideHero(speedKmh: 74, gridWidth: large.gridWidth) == 112)
        #expect(LandscapeTokens.rideHero(speedKmh: 100, gridWidth: large.gridWidth) == 96)
        #expect(LandscapeTokens.rideTurnArrow.value(gridWidth: 400) == 78)
        #expect(LandscapeTokens.rideTurnArrow.value(gridWidth: 900) == 104)
        for layout in [small, large] {
            #expect(layout.topBoxHeight + layout.fuelHeight + BentoGrid.spacing == layout.boxesHeight)
            #expect(layout.speedHeight + RideDashboardLayout.statHeight + BentoGrid.spacing == layout.boxesHeight)
        }
    }

    @Test func captionsAreNeverBelowTheMinimum() {
        let smallest = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
        #expect(smallest.pointSize >= LandscapeTokens.rideCaptionMinimum)
        #expect(DashboardTextFit.textSizes.lowerBound == .large)
    }

    @Test func largeTextHidesInTheDesignsOrder() {
        #expect(DashboardTextFit(.xxxLarge).showsScaleDetails)
        let first = DashboardTextFit(.accessibility1)
        #expect(!first.showsScaleDetails)
        #expect(!first.showsRideTitle)
        #expect(first.showsHeart)
        #expect(first.showsStatTitles)
        #expect(DashboardTextFit(.accessibility3).showsHeart)
        let last = DashboardTextFit(.accessibility4)
        #expect(!last.showsHeart)
        #expect(!last.showsStatTitles)
    }
}
