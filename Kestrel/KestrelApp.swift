import BikeKit
import NavKit
import RideActivity
import SwiftData
import SwiftUI

typealias KestrelBikeService = BikeServiceSelector<MockBikeService, BLEBikeService>

extension KestrelBikeService {
    static func make(source: BikeSource) -> KestrelBikeService {
        KestrelBikeService(
            mock: MockBikeService(),
            real: BLEBikeService(
                transport: CoreBluetoothTransport(),
                rememberedPeripheralKey: SettingsKeys.realBikePeripheral,
                openingSequenceSettings: OpeningSequenceSettings(
                    runsAfterConnectingKey: SettingsKeys.runsOpeningSequence,
                    gapKey: SettingsKeys.openingSequenceGap
                )
            ),
            source: source
        )
    }
}

@main
struct KestrelApp: App {
    @State private var bikeService: KestrelBikeService
    @State private var lastKnownBike = LastKnownBikeStore()
    @State private var rideRecording: RideRecordingService
    @State private var parkedLocation: ParkedLocationService
    @State private var rideDeletion: RideDeletion
    @State private var packetCapture: PacketCapture
    @State private var navigationSession: NavigationSession
    @State private var liveActivity: LiveActivityController
    @State private var recentDestinations = RecentDestinations()
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.mock
    @Environment(\.scenePhase) private var scenePhase
    private let modelContainer: ModelContainer
    private let navigationServices: NavigationServices

    init() {
        do {
            modelContainer = try .kestrel()
        } catch {
            fatalError("Could not open the ride store: \(error)")
        }
        let storedSource = UserDefaults.standard.string(forKey: SettingsKeys.bikeSource).flatMap(BikeSource.init(rawValue:)) ?? .mock
        let bikeService = KestrelBikeService.make(source: storedSource)
        let locationProvider = CoreLocationProvider()
        let rideRecording = RideRecordingService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            modelContext: modelContainer.mainContext
        )
        let navigationSession = NavigationSession()
        let liveActivity = LiveActivityController(host: SystemActivityHost())
        liveActivity.connect(ride: rideRecording, navigation: navigationSession)
        RideActivityRegistry.shared.handler = liveActivity
        _bikeService = State(initialValue: bikeService)
        _rideRecording = State(initialValue: rideRecording)
        _navigationSession = State(initialValue: navigationSession)
        _liveActivity = State(initialValue: liveActivity)
        _rideDeletion = State(initialValue: RideDeletion(modelContext: modelContainer.mainContext))
        _packetCapture = State(initialValue: PacketCapture(
            source: bikeService,
            mock: bikeService.mock,
            isMockActive: { bikeService.source == .mock }
        ))
        _parkedLocation = State(initialValue: ParkedLocationService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            geocoder: MapKitPlaceGeocoder(),
            modelContext: modelContainer.mainContext
        ))
        navigationServices = .forLaunch(locationProvider: locationProvider)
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
            .environment(navigationSession)
            .environment(liveActivity)
            .environment(lastKnownBike)
            .environment(bikeService)
            .preferredColorScheme(appearance.colorScheme)
                .task {
                    bikeService.start()
                    async let recording: Void = rideRecording.run()
                    async let parking: Void = parkedLocation.run()
                    async let activity: Void = liveActivity.run(ride: rideRecording, navigation: navigationSession)
                    async let lastKnown: Void = followLastKnownBike()
                    _ = await (recording, parking, activity, lastKnown)
                }
                .onChange(of: bikeSource) { _, source in
                    bikeService.select(source)
                }
                .onChange(of: scenePhase) { _, phase in
                    bikeService.real.logLifecycle(Self.lifecycleNote(for: phase))
                    if phase == .active {
                        liveActivity.appBecameActive()
                    }
                    if phase == .background {
                        lastKnownBike.save()
                    }
                }
        }
        .modelContainer(modelContainer)
    }

    static func lifecycleNote(for phase: ScenePhase) -> String {
        switch phase {
        case .active: "App active"
        case .inactive: "App inactive"
        case .background: "App in background"
        @unknown default: "App state unknown"
        }
    }

    private func followLastKnownBike() async {
        for await status in bikeService.statusUpdates() {
            lastKnownBike.record(status, from: bikeService.source)
        }
    }
}
