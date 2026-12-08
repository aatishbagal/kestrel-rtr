import BikeKit
import SwiftData
import SwiftUI

typealias KestrelBikeService = BikeServiceSelector<MockBikeService, BLEBikeService>

extension KestrelBikeService {
    static func make(source: BikeSource) -> KestrelBikeService {
        KestrelBikeService(
            mock: MockBikeService(),
            real: BLEBikeService(transport: CoreBluetoothTransport(), rememberedPeripheralKey: SettingsKeys.realBikePeripheral),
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
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.mock
    @Environment(\.scenePhase) private var scenePhase
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try .kestrel()
        } catch {
            fatalError("Could not open the ride store: \(error)")
        }
        let storedSource = UserDefaults.standard.string(forKey: SettingsKeys.bikeSource).flatMap(BikeSource.init(rawValue:)) ?? .mock
        let bikeService = KestrelBikeService.make(source: storedSource)
        let locationProvider = CoreLocationProvider()
        _bikeService = State(initialValue: bikeService)
        _rideRecording = State(initialValue: RideRecordingService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            modelContext: modelContainer.mainContext
        ))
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
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(rideSession: rideRecording, places: parkedLocation, rideDeletion: rideDeletion, packetCapture: packetCapture)
                .environment(lastKnownBike)
                .environment(bikeService)
                .preferredColorScheme(appearance.colorScheme)
                .task {
                    bikeService.start()
                    async let recording: Void = rideRecording.run()
                    async let parking: Void = parkedLocation.run()
                    async let lastKnown: Void = followLastKnownBike()
                    _ = await (recording, parking, lastKnown)
                }
                .onChange(of: bikeSource) { _, source in
                    bikeService.select(source)
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        lastKnownBike.save()
                    }
                }
        }
        .modelContainer(modelContainer)
    }

    private func followLastKnownBike() async {
        for await status in bikeService.statusUpdates() {
            lastKnownBike.record(status, from: bikeService.source)
        }
    }
}
