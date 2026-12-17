import BikeKit
import NavKit
import SwiftData
import SwiftUI

typealias KestrelBikeService = BikeServiceSelector<MockBikeService, BLEBikeService>

extension KestrelBikeService {
    static func make(
        source: BikeSource,
        transport: any BikeTransport = CoreBluetoothTransport(restorationIdentifier: CoreBluetoothTransport.restorationIdentifier),
        defaults: UserDefaults = .standard
    ) -> KestrelBikeService {
        let phoneStatusSettings = ClusterPhoneStatusSettings(
            signalBarsKey: SettingsKeys.clusterSignalBars,
            networkTypeKey: SettingsKeys.clusterNetworkType,
            fiveGPolicyKey: SettingsKeys.clusterFiveGPolicy
        )
        let phoneNetwork = CoreTelephonyNetworkReader()
        return KestrelBikeService(
            mock: MockBikeService(defaults: defaults, phoneStatusSettings: phoneStatusSettings, phoneNetwork: phoneNetwork),
            real: BLEBikeService(
                transport: transport,
                defaults: defaults,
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
    @State private var session: AppSession
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let session = AppSession(
            demoMode: DemoMode(),
            makeReal: {
                do {
                    return .real(modelContainer: try .kestrel())
                } catch {
                    fatalError("Could not open the ride store: \(error)")
                }
            },
            makeDemo: { try .demo() }
        )
        _session = State(initialValue: session)
        // Started here rather than from a view, so that a background relaunch by iOS for the bike (which may
        // not connect a scene) still restores the Bluetooth state and runs every consumer.
        session.start()
    }

    var body: some Scene {
        WindowGroup {
            ServicesRoot(services: session.services)
                .defaultAppStorage(session.services.defaults)
                .modelContainer(session.services.modelContainer)
                .environment(session.demoMode)
                // Nothing on screen carries over between the rider's own data and demo mode.
                .id(ObjectIdentifier(session.services))
                .onChange(of: scenePhase) { _, phase in
                    session.scenePhaseChanged(to: phase)
                }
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
}

// The app's screens on one set of services. Settings are read below defaultAppStorage, so demo mode has its own.
private struct ServicesRoot: View {
    let services: AppServices

    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real

    var body: some View {
        RootTabView(
            rideSession: services.rideRecording,
            places: services.parkedLocation,
            rideDeletion: services.rideDeletion,
            packetCapture: services.packetCapture,
            navigation: services.navigationServices,
            recentDestinations: services.recentDestinations
        )
        .kestrelThemed()
        .environment(services.theme)
        .environment(services.navigationSession)
        .environment(services.outside?.liveActivity)
        .environment(services.outside?.watchSync)
        .environment(services.outside?.notifications)
        .environment(services.outside?.garageReminders)
        .environment(services.outside?.widgetActions)
        .environment(services.lastKnownBike)
        .environment(services.bikeService)
        .environment(services.outside?.connectionManager)
        .environment(services.outside?.developerMode)
        .environment(\.isDemoMode, services.isDemo)
        .preferredColorScheme(appearance.colorScheme)
        .onChange(of: bikeSource) { _, stored in
            services.storedBikeSourceChanged(to: stored)
        }
    }
}
