import BikeKit
import SwiftUI

struct RootTabView: View {
    enum Destination: Hashable {
        case home, rides, places, settings, navigate
    }

    let bikeService: any BikeService

    @State private var selection = Destination.home
    @State private var rideSession = RideSession()

    var body: some View {
        @Bindable var rideSession = rideSession

        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView(session: rideSession) { selection = $0 }
            }
            Tab("Rides", systemImage: "road.lanes", value: .rides) {
                RidesView()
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
        .rideAccessory(rideSession)
        .fullScreenCover(isPresented: $rideSession.isRideScreenPresented) {
            RideView(session: rideSession)
        }
        .task {
            await rideSession.observe(bikeService)
        }
    }
}

private struct RideAccessory: View {
    let session: RideSession

    var body: some View {
        if let ride = session.activeRide {
            Button {
                session.isRideScreenPresented = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "motorcycle")
                    Text(ride.kind == .sortie ? "Sortie · Recording" : "Recording")
                    Spacer(minLength: 8)
                    Text(ride.startedAt, style: .timer)
                        .monospacedDigit()
                }
                .font(.kestrelLabelEmphasized)
                .foregroundStyle(Color.bone)
                .padding(.horizontal, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the ride screen")
        }
    }
}

private extension View {
    @ViewBuilder
    func rideAccessory(_ session: RideSession) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: session.activeRide != nil && !session.isRideScreenPresented) {
                RideAccessory(session: session)
            }
        } else {
            self
        }
    }
}

#Preview {
    RootTabView(bikeService: MockBikeService())
        .preferredColorScheme(.dark)
}
