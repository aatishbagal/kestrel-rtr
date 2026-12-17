import SwiftUI

@main
struct KestrelWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .task {
                    model.start()
                }
        }
    }
}
