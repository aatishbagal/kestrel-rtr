import BikeKit
import SwiftUI

@main
struct KestrelApp: App {
    @State private var bikeService = MockBikeService()
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark

    var body: some Scene {
        WindowGroup {
            RootTabView(bikeService: bikeService)
                .preferredColorScheme(appearance.colorScheme)
                .task {
                    bikeService.start()
                }
        }
    }
}
