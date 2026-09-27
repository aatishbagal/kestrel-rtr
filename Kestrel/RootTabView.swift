import SwiftUI

struct RootTabView: View {
    enum Destination: Hashable {
        case home, rides, places, settings, navigate
    }

    @State private var selection = Destination.home

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: .home) {
                HomePlaceholderView()
            }
            Tab("Rides", systemImage: "road.lanes", value: .rides) {
                RidesPlaceholderView()
            }
            Tab("Places", systemImage: "mappin.and.ellipse", value: .places) {
                PlacesPlaceholderView()
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsPlaceholderView()
            }
            Tab("Navigate", systemImage: "arrow.triangle.turn.up.right.diamond", value: .navigate, role: .search) {
                NavigatePlaceholderView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

#Preview {
    RootTabView()
        .preferredColorScheme(.dark)
}
