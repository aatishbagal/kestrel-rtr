import BikeKit
import NavKit
import SwiftUI

// The full-screen cover of a ride: the portrait ride screen, or the dashboard while the phone is held
// horizontally. It allows the rotation and keeps the screen on for the dashboard.
struct RideScreen: View {
    let session: RideRecordingService
    var openNavigate: () -> Void = {}

    @State private var pace = DashboardPace.current
    @State private var slowedStatus: BikeStatus?
    @State private var isArrivalShown = true
    @State private var awake = ScreenAwakeHold(idleTimer: UIApplication.shared)

    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isDemoMode) private var isDemoMode
    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?
    @Environment(LastKnownBikeStore.self) private var lastKnownBike: LastKnownBikeStore?
    @Environment(NavigationSession.self) private var navigation: NavigationSession?

    private var showsDashboard: Bool {
        verticalSizeClass == .compact
    }

    private var holdsScreen: Bool {
        DashboardAwakeRule.shouldHold(
            isDashboardPresented: showsDashboard && session.isRideScreenPresented,
            isRideActive: session.activeRide != nil,
            scenePhase: scenePhase
        )
    }

    private var isNavigating: Bool {
        navigation?.isActive == true
    }

    private var hasArrived: Bool {
        isNavigating && navigation?.guidance?.state.status == .arrived
    }

    var body: some View {
        Group {
            if showsDashboard {
                RideDashboardView(
                    content: content,
                    pace: pace,
                    isRideShort: session.isActiveRideShort,
                    minimise: { session.isRideScreenPresented = false },
                    endRide: { session.endRide(saving: $0) }
                )
            } else {
                RideView(session: session, openNavigate: openNavigate)
            }
        }
        .onAppear(perform: updateOrientation)
        .onChange(of: session.isRideScreenPresented, updateOrientation)
        .onDisappear {
            OrientationPolicy.shared.update(isRideScreenPresented: false, isRideActive: false)
            awake.update(holding: false)
        }
        .onChange(of: holdsScreen, initial: true) { _, holds in
            awake.update(holding: holds)
        }
        .onChange(of: isNavigating) {
            // Navigation puts the idle timer back in the same update, so this runs after it.
            Task { awake.reclaim() }
        }
        .task(id: hasArrived) {
            isArrivalShown = true
            guard hasArrived else { return }
            try? await Task.sleep(for: .seconds(RideDashboardContent.arrivedDuration))
            guard !Task.isCancelled else { return }
            isArrivalShown = false
        }
        .task(id: pace.isSlowed) {
            guard pace.isSlowed else {
                slowedStatus = nil
                return
            }
            while !Task.isCancelled {
                slowedStatus = session.status
                try? await Task.sleep(for: .seconds(DashboardPace.slowedRefreshInterval))
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: ProcessInfo.thermalStateDidChangeNotification).map({ _ in }) {
                pace = .current
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange).map({ _ in }) {
                pace = .current
            }
        }
    }

    private func updateOrientation() {
        OrientationPolicy.shared.update(
            isRideScreenPresented: session.isRideScreenPresented,
            isRideActive: session.activeRide != nil
        )
    }

    private var content: RideDashboardContent {
        var content = RideDashboardContent(
            ride: session.activeRide,
            status: slowedStatus ?? session.status,
            connection: connection?.state,
            lastKnown: lastKnownBike?.value(for: bikeSource),
            guidance: navigation?.guidance?.state,
            destinationName: navigation?.destination?.name,
            isNavigating: isNavigating,
            isArrivalShown: isArrivalShown,
            now: .now
        )
        content.rideTitle = content.rideTitle.labelledDemo(isDemoMode)
        return content
    }
}
