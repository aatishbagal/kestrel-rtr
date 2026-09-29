import BikeKit
import SwiftData
import SwiftUI

@main
struct KestrelApp: App {
    @State private var bikeService: MockBikeService
    @State private var rideRecording: RideRecordingService
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try .kestrel()
        } catch {
            fatalError("Could not open the ride store: \(error)")
        }
        let bikeService = MockBikeService()
        _bikeService = State(initialValue: bikeService)
        _rideRecording = State(initialValue: RideRecordingService(
            bikeService: bikeService,
            locationProvider: CoreLocationProvider(),
            modelContext: modelContainer.mainContext
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(rideSession: rideRecording)
                .preferredColorScheme(appearance.colorScheme)
                .task {
                    bikeService.start()
                    await rideRecording.run()
                }
        }
        .modelContainer(modelContainer)
    }
}
