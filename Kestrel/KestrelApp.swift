import BikeKit
import SwiftUI

@main
struct KestrelApp: App {
    @State private var bikeService = MockBikeService()

    var body: some Scene {
        WindowGroup {
            RootTabView(bikeService: bikeService)
                .preferredColorScheme(.dark)
                .task {
                    bikeService.start()
                }
        }
    }
}
