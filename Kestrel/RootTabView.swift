import BikeKit
import SwiftUI

struct RootTabView: View {
    enum Destination: Hashable {
        case home, rides, settings, navigate
    }

    let bikeService: any BikeService

    @State private var selection = Destination.home
    @State private var rideSession = RideSession()

    @State private var isShortRidePromptDeferred = false

    @Environment(\.scenePhase) private var scenePhase

    private var isShortRidePromptPresented: Binding<Bool> {
        Binding {
            rideSession.pendingShortRide != nil && scenePhase == .active && !rideSession.isRideScreenPresented && !isShortRidePromptDeferred
        } set: { isPresented in
            if !isPresented {
                isShortRidePromptDeferred = true
            }
        }
    }

    var body: some View {
        @Bindable var rideSession = rideSession

        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView(session: rideSession) { selection = $0 }
            }
            Tab("Rides", systemImage: "road.lanes", value: .rides) {
                RidesView()
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView(session: rideSession)
            }
            Tab("Navigate", systemImage: "arrow.triangle.turn.up.right.diamond", value: .navigate, role: .search) {
                NavigatePlaceholderView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(trigger: rideSession.activeRide?.id) { old, new in
            if old == nil, new != nil, rideSession.activeRide?.kind == .sortie { return .start }
            if old != nil, new == nil { return .stop }
            return nil
        }
        .rideAccessory(rideSession)
        .fullScreenCover(isPresented: $rideSession.isRideScreenPresented) {
            RideView(session: rideSession)
        }
        .alert("Short ride", isPresented: isShortRidePromptPresented, presenting: rideSession.pendingShortRide) { _ in
            Button("Save anyway") { rideSession.resolvePendingShortRide() }
            Button("Discard ride", role: .destructive) { rideSession.resolvePendingShortRide() }
            Button("Decide later", role: .cancel) {}
        } message: { ride in
            Text("Your \(ride.formattedDistance) ride from \(ride.startedAt.formatted(date: .omitted, time: .shortened)) ended when your bike disconnected. Save it anyway or discard it?")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                isShortRidePromptDeferred = false
            }
        }
        .onChange(of: rideSession.pendingShortRide?.id) {
            isShortRidePromptDeferred = false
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
