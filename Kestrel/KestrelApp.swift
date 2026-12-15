import BikeKit
import NavKit
import OSLog
import RideActivity
import SwiftData
import SwiftUI

typealias KestrelBikeService = BikeServiceSelector<MockBikeService, BLEBikeService>

extension KestrelBikeService {
    static func make(source: BikeSource) -> KestrelBikeService {
        let phoneStatusSettings = ClusterPhoneStatusSettings(
            signalBarsKey: SettingsKeys.clusterSignalBars,
            networkTypeKey: SettingsKeys.clusterNetworkType,
            fiveGPolicyKey: SettingsKeys.clusterFiveGPolicy
        )
        let phoneNetwork = CoreTelephonyNetworkReader()
        return KestrelBikeService(
            mock: MockBikeService(phoneStatusSettings: phoneStatusSettings, phoneNetwork: phoneNetwork),
            real: BLEBikeService(
                transport: CoreBluetoothTransport(restorationIdentifier: CoreBluetoothTransport.restorationIdentifier),
                rememberedPeripheralKey: SettingsKeys.realBikePeripheral,
                openingSequenceSettings: OpeningSequenceSettings(
                    runsAfterConnectingKey: SettingsKeys.runsOpeningSequence,
                    gapKey: SettingsKeys.openingSequenceGap
                ),
                phoneStatusSettings: phoneStatusSettings,
                phoneNetwork: phoneNetwork
            ),
            source: source
        )
    }
}

extension BikeConnectionManager {
    static func make(for bikeService: KestrelBikeService, developerMode: DeveloperMode, defaults: UserDefaults = .standard) -> BikeConnectionManager {
        let manager = BikeConnectionManager(
            service: bikeService.real,
            source: bikeService.source,
            defaults: defaults,
            settings: BikeConnectionSettings(
                pairedKey: SettingsKeys.bikePaired,
                connectsAutomaticallyKey: SettingsKeys.connectsAutomatically,
                sequenceRanOnLinkKey: SettingsKeys.openingSequenceRanOnLink
            )
        )
        // Developer mode is held strongly: it keeps no reference back to the manager.
        manager.onSelectSource = { [weak bikeService, weak manager, developerMode] source in
            // Outside Developer mode the manager's own switch to demo data (no usable Bluetooth, or the bike
            // was forgotten) is not applied: Kestrel stays on the real bike and shows the real state.
            guard developerMode.allowsAutomaticSwitch(to: source) else {
                bikeService?.real.logLifecycle("Demo data is only available in Developer mode: staying on the real bike")
                return
            }
            defaults.set(source.rawValue, forKey: SettingsKeys.bikeSource)
            bikeService?.select(source)
            manager?.sourceChanged(to: source)
        }
        return manager
    }
}

@main
struct KestrelApp: App {
    @UIApplicationDelegateAdaptor(KestrelAppDelegate.self) private var appDelegate
    @State private var bikeService: KestrelBikeService
    @State private var connectionManager: BikeConnectionManager
    @State private var lastKnownBike: LastKnownBikeStore
    @State private var rideRecording: RideRecordingService
    @State private var parkedLocation: ParkedLocationService
    @State private var rideDeletion: RideDeletion
    @State private var packetCapture: PacketCapture
    @State private var navigationSession: NavigationSession
    @State private var liveActivity: LiveActivityController
    @State private var watchSync: WatchSyncService
    @State private var notifications: NotificationService
    @State private var garageReminders: GarageReminderService
    @State private var widgetActions: WidgetActionHandler
    @State private var recentDestinations = RecentDestinations()
    @State private var developerMode: DeveloperMode
    @State private var theme: ThemeStore
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @Environment(\.scenePhase) private var scenePhase
    private let modelContainer: ModelContainer
    private let navigationServices: NavigationServices

    init() {
        do {
            modelContainer = try .kestrel()
        } catch {
            fatalError("Could not open the ride store: \(error)")
        }
        let developerMode = DeveloperMode()
        let bikeService = KestrelBikeService.make(source: developerMode.enforceSource())
        let locationProvider = CoreLocationProvider()
        let rideRecording = RideRecordingService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            modelContext: modelContainer.mainContext
        )
        let navigationSession = NavigationSession()
        let liveActivity = LiveActivityController(host: SystemActivityHost())
        let modelContext = modelContainer.mainContext
        Self.assignBikeIDs(in: modelContext)
        liveActivity.bikeName = { Bike.displayName(in: modelContext) }
        liveActivity.connect(ride: rideRecording, navigation: navigationSession)
        RideActivityRegistry.shared.handler = liveActivity
        let watchSync = WatchSyncService(host: SystemWatchSession())
        let connectionManager = BikeConnectionManager.make(for: bikeService, developerMode: developerMode)
        developerMode.onSourceRequired = { [weak bikeService, weak connectionManager] source in
            bikeService?.select(source)
            connectionManager?.sourceChanged(to: source)
        }
        let lastKnownBike = LastKnownBikeStore()
        _developerMode = State(initialValue: developerMode)
        _bikeService = State(initialValue: bikeService)
        _connectionManager = State(initialValue: connectionManager)
        _lastKnownBike = State(initialValue: lastKnownBike)
        _rideRecording = State(initialValue: rideRecording)
        _navigationSession = State(initialValue: navigationSession)
        _liveActivity = State(initialValue: liveActivity)
        _watchSync = State(initialValue: watchSync)
        let rideDeletion = RideDeletion(modelContext: modelContainer.mainContext)
        _rideDeletion = State(initialValue: rideDeletion)
        // Made here, before launching finishes, so that the tap that launched the app is delivered.
        let notifications = NotificationService(
            host: SystemNotificationHost(),
            isAppActive: { UIApplication.shared.applicationState == .active }
        )
        notifications.connect(ride: rideRecording, deletion: rideDeletion)
        _notifications = State(initialValue: notifications)
        let garageReminders = GarageReminderService(
            notifications: notifications,
            modelContext: modelContext,
            odometerKm: { lastKnownBike.value(for: .real)?.odometerKm }
        )
        lastKnownBike.onOdometer = { [weak garageReminders] source, km in
            if source == .real {
                garageReminders?.odometerChanged(to: km)
            }
        }
        _garageReminders = State(initialValue: garageReminders)
        _packetCapture = State(initialValue: PacketCapture(
            source: bikeService,
            mock: bikeService.mock,
            isMockActive: { bikeService.source == .mock }
        ))
        let parkedLocation = ParkedLocationService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            geocoder: MapKitPlaceGeocoder(),
            modelContext: modelContainer.mainContext
        )
        _parkedLocation = State(initialValue: parkedLocation)
        navigationServices = .forLaunch(locationProvider: locationProvider)
        let widgetActions = WidgetActionHandler(
            rideRecording: rideRecording,
            places: parkedLocation,
            modelContext: modelContext,
            isLocationDenied: { locationProvider.isAuthorizationDenied }
        )
        WidgetActionRegistry.shared.handler = widgetActions
        _widgetActions = State(initialValue: widgetActions)
        let theme = ThemeStore()
        _theme = State(initialValue: theme)
        let widgetSnapshots = WidgetSnapshotService(
            modelContext: modelContext,
            rideRecording: rideRecording,
            bike: { lastKnownBike.value(for: bikeService.source) },
            theme: { theme.theme }
        )
        theme.onChange = { [weak widgetSnapshots] in
            widgetSnapshots?.themeChanged()
        }
        widgetActions.onRecordingChanged = { [weak widgetSnapshots] in
            widgetSnapshots?.refresh()
        }
        // Started here rather than from a view, so that a background relaunch by iOS for the bike (which may
        // not connect a scene) still restores the Bluetooth state and runs every consumer.
        Task {
            bikeService.start()
            connectionManager.start()
            async let recording: Void = rideRecording.run()
            async let parking: Void = parkedLocation.run()
            async let activity: Void = liveActivity.run(ride: rideRecording, navigation: navigationSession)
            async let watch: Void = watchSync.run(ride: rideRecording, navigation: navigationSession, bike: bikeService)
            async let lastKnown: Void = Self.follow(bikeService, into: lastKnownBike)
            // Also on a launch in the background: reading the permission fills the pending reminders up again.
            async let reminders: Void = notifications.refreshAuthorization()
            async let widgets: Void = widgetSnapshots.run()
            _ = await (recording, parking, activity, watch, lastKnown, reminders, widgets)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(
                rideSession: rideRecording,
                places: parkedLocation,
                rideDeletion: rideDeletion,
                packetCapture: packetCapture,
                navigation: navigationServices,
                recentDestinations: recentDestinations
            )
            .kestrelThemed()
            .environment(theme)
            .environment(navigationSession)
            .environment(liveActivity)
            .environment(watchSync)
            .environment(notifications)
            .environment(garageReminders)
            .environment(widgetActions)
            .environment(lastKnownBike)
            .environment(bikeService)
            .environment(connectionManager)
            .environment(developerMode)
            .preferredColorScheme(appearance.colorScheme)
                .onChange(of: bikeSource) { _, stored in
                    // A stored demo choice outside Developer mode is put back to the real bike at once.
                    let source = BikeSourceRule.effective(stored: stored, isDeveloperModeOn: developerMode.isOn)
                    if source != stored {
                        developerMode.enforceSource()
                    }
                    bikeService.select(source)
                    connectionManager.sourceChanged(to: source)
                }
                .onChange(of: scenePhase) { _, phase in
                    bikeService.real.logLifecycle(Self.lifecycleNote(for: phase))
                    connectionManager.appActivityChanged(Self.activity(for: phase))
                    if phase == .active {
                        liveActivity.appBecameActive()
                        // A Bike record from before 0.26.0 can arrive from iCloud at any time.
                        Self.assignBikeIDs(in: modelContainer.mainContext)
                        Task {
                            await notifications.refreshAuthorization()
                            garageReminders.refresh()
                        }
                    }
                    if phase == .background {
                        lastKnownBike.save()
                    }
                }
        }
        .modelContainer(modelContainer)
    }

    private static func assignBikeIDs(in context: ModelContext) {
        do {
            try Bike.assignIDs(in: context)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "Bike").error("Could not give the bike its id")
        }
    }

    static func lifecycleNote(for phase: ScenePhase) -> String {
        switch phase {
        case .active: "App active"
        case .inactive: "App inactive"
        case .background: "App in background"
        @unknown default: "App state unknown"
        }
    }

    static func activity(for phase: ScenePhase) -> BikeAppActivity {
        switch phase {
        case .active: .active
        case .background: .background
        case .inactive: .inactive
        @unknown default: .inactive
        }
    }

    private static func follow(_ bikeService: KestrelBikeService, into lastKnownBike: LastKnownBikeStore) async {
        for await status in bikeService.statusUpdates() {
            lastKnownBike.record(status, from: bikeService.source)
        }
    }
}
