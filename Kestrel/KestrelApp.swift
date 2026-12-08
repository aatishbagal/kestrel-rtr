import BikeKit
import NavKit
import SwiftData
import SwiftUI

@main
struct KestrelApp: App {
    @State private var bikeService: MockBikeService
    @State private var rideRecording: RideRecordingService
    @State private var parkedLocation: ParkedLocationService
    @State private var rideDeletion: RideDeletion
    @State private var packetCapture: PacketCapture
    @State private var navigationSession = NavigationSession()
    @State private var recentDestinations = RecentDestinations()
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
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
        _bikeService = State(initialValue: bikeService)
        _rideRecording = State(initialValue: RideRecordingService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            modelContext: modelContainer.mainContext
        ))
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
            .preferredColorScheme(appearance.colorScheme)
                .task {
                    bikeService.start()
                    async let recording: Void = rideRecording.run()
                    async let parking: Void = parkedLocation.run()
                    _ = await (recording, parking)
                }
        }
        .modelContainer(modelContainer)
    }
}
