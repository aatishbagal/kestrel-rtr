import BikeKit
import NavKit
import RideActivity
import SwiftData
import SwiftUI

@main
struct KestrelApp: App {
    @State private var bikeService: MockBikeService
    @State private var rideRecording: RideRecordingService
    @State private var parkedLocation: ParkedLocationService
    @State private var rideDeletion: RideDeletion
    @State private var packetCapture: PacketCapture
    @State private var navigationSession: NavigationSession
    @State private var liveActivity: LiveActivityController
    @State private var recentDestinations = RecentDestinations()
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
    @Environment(\.scenePhase) private var scenePhase
    private let modelContainer: ModelContainer
    private let navigationServices: NavigationServices

    init() {
        do {
            modelContainer = try .kestrel()
        } catch {
            fatalError("Could not open the ride store: \(error)")
        }
        let bikeService = MockBikeService()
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
        _packetCapture = State(initialValue: PacketCapture(bikeService: bikeService))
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
            .preferredColorScheme(appearance.colorScheme)
                .task {
                    bikeService.start()
                    async let recording: Void = rideRecording.run()
                    async let parking: Void = parkedLocation.run()
                    async let activity: Void = liveActivity.run(ride: rideRecording, navigation: navigationSession)
                    _ = await (recording, parking, activity)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        liveActivity.appBecameActive()
                    }
                }
        }
        .modelContainer(modelContainer)
    }
}
