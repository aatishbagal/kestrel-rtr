import BikeKit
import SwiftData
import SwiftUI

@main
struct KestrelApp: App {
    @State private var bikeService = MockBikeService()
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
    private let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try .kestrel()
        } catch {
            fatalError("Could not open the ride store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(bikeService: bikeService)
                .preferredColorScheme(appearance.colorScheme)
                .task {
                    bikeService.start()
                }
        }
        .modelContainer(modelContainer)
    }
}
