import BikeKit
import Foundation
import NavKit
import OSLog
import RideActivity
import SwiftData
import SwiftUI

// Every service behind the app's screens, as one set. There are two: the rider's own, and demo mode's. Demo mode
// uses no flags inside the real services; it gets a set of its own in which nothing leads outside the app.
final class AppServices {
    // The services that leave the app: the bike's connection rules, the Live Activity, the Watch, notifications,
    // the widgets and Developer mode. Demo mode has none of them, and every screen already copes without.
    struct Outside {
        let connectionManager: BikeConnectionManager
        let developerMode: DeveloperMode
        let liveActivity: LiveActivityController
        let watchSync: WatchSyncService
        let notifications: NotificationService
        let garageReminders: GarageReminderService
        let widgetActions: WidgetActionHandler
        let widgetSnapshots: WidgetSnapshotService
    }

    let modelContainer: ModelContainer
    let defaults: UserDefaults
    let bikeService: KestrelBikeService
    let lastKnownBike: LastKnownBikeStore
    let rideRecording: RideRecordingService
    let parkedLocation: ParkedLocationService
    let rideDeletion: RideDeletion
    let packetCapture: PacketCapture
    let navigationSession: NavigationSession
    let navigationServices: NavigationServices
    let recentDestinations: RecentDestinations
    let theme: ThemeStore
    let outside: Outside?

    // Set by demo mode: clears its settings.
    var onEnd: () -> Void = {}

    private var running: Task<Void, Never>?
    private var hasStarted = false

    init(
        modelContainer: ModelContainer,
        defaults: UserDefaults,
        bikeService: KestrelBikeService,
        lastKnownBike: LastKnownBikeStore,
        rideRecording: RideRecordingService,
        parkedLocation: ParkedLocationService,
        rideDeletion: RideDeletion,
        navigationSession: NavigationSession,
        navigationServices: NavigationServices,
        theme: ThemeStore,
        outside: Outside?
    ) {
        self.modelContainer = modelContainer
        self.defaults = defaults
        self.bikeService = bikeService
        self.lastKnownBike = lastKnownBike
        self.rideRecording = rideRecording
        self.parkedLocation = parkedLocation
        self.rideDeletion = rideDeletion
        self.navigationSession = navigationSession
        self.navigationServices = navigationServices
        self.theme = theme
        self.outside = outside
        packetCapture = PacketCapture(
            source: bikeService,
            mock: bikeService.mock,
            isMockActive: { bikeService.source == .mock }
        )
        recentDestinations = RecentDestinations(defaults: defaults)
    }

    var isDemo: Bool {
        outside == nil
    }

    var isRunning: Bool {
        running != nil
    }

    // Why these services cannot make way for demo mode now.
    var demoObstacle: String? {
        if rideRecording.activeRide != nil {
            return "A ride is recording. End it before you start demo mode."
        }
        if rideRecording.pendingShortRide != nil {
            return "A short ride is waiting for you to save or discard it."
        }
        if navigationSession.isActive {
            return "Navigation is running. End it before you start demo mode."
        }
        return nil
    }

    // Starts the bike and every consumer, the first time and again after a suspend.
    func start() {
        guard running == nil else { return }
        if let outside {
            RideActivityRegistry.shared.handler = outside.liveActivity
            WidgetActionRegistry.shared.handler = outside.widgetActions
        }
        let isFirstStart = !hasStarted
        hasStarted = true
        running = Task {
            bikeService.start()
            if let outside {
                if isFirstStart {
                    outside.connectionManager.start()
                } else {
                    outside.connectionManager.sourceChanged(to: bikeService.source)
                }
            }
            async let recording: Void = rideRecording.run()
            async let parking: Void = parkedLocation.run()
            async let lastKnown: Void = follow()
            async let activity: Void? = outside?.liveActivity.run(ride: rideRecording, navigation: navigationSession)
            async let watch: Void? = outside?.watchSync.run(ride: rideRecording, navigation: navigationSession, bike: bikeService)
            // Also on a launch in the background: reading the permission fills the pending reminders up again.
            async let reminders: Void? = outside?.notifications.refreshAuthorization()
            async let widgets: Void? = outside?.widgetSnapshots.run()
            _ = await (recording, parking, lastKnown, activity, watch, reminders, widgets)
        }
    }

    // Pauses the rider's own services while demo mode runs. Nothing is lost: start() picks up where they were.
    // The consumers stop first, so that letting go of the bike does not read as parking it.
    func suspend() {
        guard running != nil else { return }
        outside?.connectionManager.endPairing()
        rideDeletion.commit()
        running?.cancel()
        running = nil
        outside?.widgetSnapshots.suspend()
        bikeService.stop()
        outside?.connectionManager.sourceChanged(to: .mock)
        // Reading the status that stopping left behind turns location updates off.
        rideRecording.apply(bikeService.status)
        outside?.watchSync.update(WatchSyncService.inputs(ride: rideRecording, navigation: navigationSession, bike: bikeService.status))
        lastKnownBike.save()
        RideActivityRegistry.shared.handler = nil
        WidgetActionRegistry.shared.handler = nil
    }

    // Ends demo mode's services for good, with whatever was running in them.
    func end() {
        rideRecording.endRide(saving: false)
        rideRecording.isRideScreenPresented = false
        navigationSession.end()
        OrientationPolicy.shared.update(isRideScreenPresented: false, isRideActive: false)
        // Demo navigation keeps the screen on, and its screen is gone before it can let go.
        UIApplication.shared.isIdleTimerDisabled = false
        running?.cancel()
        running = nil
        bikeService.stop()
        rideRecording.apply(bikeService.status)
        onEnd()
    }

    func scenePhaseChanged(to phase: ScenePhase) {
        if phase == .background {
            lastKnownBike.save()
        }
        guard let outside else { return }
        bikeService.real.logLifecycle(KestrelApp.lifecycleNote(for: phase))
        outside.connectionManager.appActivityChanged(KestrelApp.activity(for: phase))
        guard phase == .active else { return }
        outside.liveActivity.appBecameActive()
        // A Bike record from before 0.26.0 can arrive from iCloud at any time.
        Self.assignBikeIDs(in: modelContainer.mainContext)
        Task {
            await outside.notifications.refreshAuthorization()
            outside.garageReminders.refresh()
        }
    }

    func storedBikeSourceChanged(to stored: BikeSource) {
        guard let outside else { return }
        // A stored demo choice outside Developer mode is put back to the real bike at once.
        let source = BikeSourceRule.effective(stored: stored, isDeveloperModeOn: outside.developerMode.isOn)
        if source != stored {
            outside.developerMode.enforceSource()
        }
        bikeService.select(source)
        outside.connectionManager.sourceChanged(to: source)
    }

    private func follow() async {
        for await status in bikeService.statusUpdates() {
            lastKnownBike.record(status, from: bikeService.source)
        }
    }

    static func assignBikeIDs(in context: ModelContext) {
        do {
            try Bike.assignIDs(in: context)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "Bike").error("Could not give the bike its id")
        }
    }
}

extension AppServices {
    // The rider's own services. The parameters are for tests, which must not reach the system or the app group.
    static func real(
        modelContainer: ModelContainer,
        defaults: UserDefaults = .standard,
        transport: (any BikeTransport)? = nil,
        activityHost: (any ActivityHosting)? = nil,
        watchHost: (any WatchSessionHosting)? = nil,
        notificationHost: (any NotificationHosting)? = nil,
        widgetStore: WidgetSnapshotStore = .shared,
        sharedTheme: UserDefaults? = SharedTheme.defaults
    ) -> AppServices {
        let modelContext = modelContainer.mainContext
        assignBikeIDs(in: modelContext)
        let developerMode = DeveloperMode(defaults: defaults)
        let bikeService = KestrelBikeService.make(
            source: developerMode.enforceSource(),
            transport: transport ?? CoreBluetoothTransport(restorationIdentifier: CoreBluetoothTransport.restorationIdentifier),
            defaults: defaults
        )
        let connectionManager = BikeConnectionManager.make(for: bikeService, developerMode: developerMode, defaults: defaults)
        developerMode.onSourceRequired = { [weak bikeService, weak connectionManager] source in
            bikeService?.select(source)
            connectionManager?.sourceChanged(to: source)
        }
        let locationProvider = CoreLocationProvider()
        let rideRecording = RideRecordingService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            modelContext: modelContext,
            detectsRidesAutomatically: { defaults.object(forKey: SettingsKeys.detectsRidesAutomatically) as? Bool ?? true }
        )
        let navigationSession = NavigationSession()
        let liveActivity = LiveActivityController(host: activityHost ?? SystemActivityHost())
        liveActivity.bikeName = { Bike.displayName(in: modelContext) }
        liveActivity.connect(ride: rideRecording, navigation: navigationSession)
        let rideDeletion = RideDeletion(modelContext: modelContext)
        // Made here, before launching finishes, so that the tap that launched the app is delivered.
        let notifications = NotificationService(
            host: notificationHost ?? SystemNotificationHost(),
            defaults: defaults,
            isAppActive: { UIApplication.shared.applicationState == .active }
        )
        notifications.connect(ride: rideRecording, deletion: rideDeletion)
        let lastKnownBike = LastKnownBikeStore(defaults: defaults)
        let garageReminders = GarageReminderService(
            notifications: notifications,
            modelContext: modelContext,
            defaults: defaults,
            odometerKm: { lastKnownBike.value(for: .real)?.odometerKm }
        )
        lastKnownBike.onOdometer = { [weak garageReminders] source, km in
            if source == .real {
                garageReminders?.odometerChanged(to: km)
            }
        }
        let parkedLocation = ParkedLocationService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            geocoder: MapKitPlaceGeocoder(),
            modelContext: modelContext
        )
        let widgetActions = WidgetActionHandler(
            rideRecording: rideRecording,
            places: parkedLocation,
            modelContext: modelContext,
            isLocationDenied: { locationProvider.isAuthorizationDenied }
        )
        let theme = ThemeStore(defaults: defaults, shared: sharedTheme)
        let widgetSnapshots = WidgetSnapshotService(
            store: widgetStore,
            modelContext: modelContext,
            rideRecording: rideRecording,
            bike: { lastKnownBike.value(for: bikeService.source) },
            theme: { theme.theme }
        )
        theme.onChange = { [weak widgetSnapshots] in
            widgetSnapshots?.themeChanged()
        }
        theme.onTypefaceChange = { [weak widgetSnapshots] in
            widgetSnapshots?.typefaceChanged()
        }
        widgetActions.onRecordingChanged = { [weak widgetSnapshots] in
            widgetSnapshots?.refresh()
        }
        return AppServices(
            modelContainer: modelContainer,
            defaults: defaults,
            bikeService: bikeService,
            lastKnownBike: lastKnownBike,
            rideRecording: rideRecording,
            parkedLocation: parkedLocation,
            rideDeletion: rideDeletion,
            navigationSession: navigationSession,
            navigationServices: .forLaunch(locationProvider: locationProvider, defaults: defaults),
            theme: theme,
            outside: Outside(
                connectionManager: connectionManager,
                developerMode: developerMode,
                liveActivity: liveActivity,
                watchSync: WatchSyncService(host: watchHost ?? SystemWatchSession(), defaults: defaults),
                notifications: notifications,
                garageReminders: garageReminders,
                widgetActions: widgetActions,
                widgetSnapshots: widgetSnapshots
            )
        )
    }
}
