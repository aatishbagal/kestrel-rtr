import BikeKit
import SwiftUI

@main
struct KestrelApp: App {
    @State private var bikeService = MockBikeService()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .preferredColorScheme(.dark)
                .task {
                    bikeService.start()
                }
        }
    }
}
