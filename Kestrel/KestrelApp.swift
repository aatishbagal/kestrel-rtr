import BikeKit
import SwiftUI

@main
struct KestrelApp: App {
    @State private var bikeService = MockBikeService()

    var body: some Scene {
        WindowGroup {
            DebugBikeView(service: bikeService)
                .preferredColorScheme(.dark)
                .task {
                    bikeService.start()
                }
        }
    }
}
