import BikeKit
import SwiftData
import SwiftUI

struct RootTabView: View {
    enum Destination: Hashable {
        case home, rides, settings, navigate
    }

    let rideSession: RideRecordingService
    let places: ParkedLocationService

    @State private var selection = Destination.home
    @State private var isShortRidePromptDeferred = false

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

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
                PlacesView(places: places)
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(trigger: rideSession.activeRide?.id) { old, new in
            guard isHapticsEnabled else { return nil }
            if old == nil, new != nil, rideSession.activeRide?.kind == .sortie { return .start }
            if old != nil, new == nil { return .stop }
            return nil
        }
        .sensoryFeedback(trigger: rideSession.lastSavedRideID) { _, new in
            isHapticsEnabled && new != nil ? .success : nil
        }
        .rideAccessory(rideSession)
        .fullScreenCover(isPresented: $rideSession.isRideScreenPresented) {
            RideView(session: rideSession)
        }
        .alert("Short ride", isPresented: isShortRidePromptPresented, presenting: rideSession.pendingShortRide) { _ in
            Button("Save anyway") { rideSession.resolvePendingShortRide(saving: true) }
            Button("Discard ride", role: .destructive) { rideSession.resolvePendingShortRide(saving: false) }
            Button("Decide later", role: .cancel) {}
        } message: { pending in
            Text(shortRideMessage(for: pending))
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                isShortRidePromptDeferred = false
            }
        }
        .onChange(of: rideSession.pendingShortRide?.ride.id) {
            isShortRidePromptDeferred = false
        }
    }

    private func shortRideMessage(for pending: RideRecordingService.PendingShortRide) -> String {
        let distance = RideRecordingService.ActiveRide.formattedDistance(pending.ride.distance)
        let time = pending.ride.startDate.formatted(date: .omitted, time: .shortened)
        let cause = switch pending.reason {
        case .disconnected: "your bike disconnected"
        case .stopped: "you stopped moving"
        }
        return "Your \(distance) ride from \(time) ended when \(cause). Save it anyway or discard it?"
    }
}

private struct RideAccessory: View {
    let session: RideRecordingService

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
    func rideAccessory(_ session: RideRecordingService) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: session.activeRide != nil && !session.isRideScreenPresented) {
                RideAccessory(session: session)
            }
        } else {
            self
        }
    }
}

#Preview(traits: .seededData) {
    @Previewable @Environment(\.modelContext) var modelContext
    let bikeService = MockBikeService()
    let locationProvider = CoreLocationProvider()
    let session = RideRecordingService(bikeService: bikeService, locationProvider: locationProvider, modelContext: modelContext)
    let places = ParkedLocationService(bikeService: bikeService, locationProvider: locationProvider, geocoder: MapKitPlaceGeocoder(), modelContext: modelContext)
    RootTabView(rideSession: session, places: places)
        .preferredColorScheme(.dark)
        .task {
            bikeService.start()
            async let recording: Void = session.run()
            async let parking: Void = places.run()
            _ = await (recording, parking)
        }
}
