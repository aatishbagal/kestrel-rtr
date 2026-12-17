import BikeKit
import NavKit
import RideActivity
import SwiftData
import SwiftUI

struct RootTabView: View {
    enum Destination: Hashable {
        case home, rides, settings, garage, navigate
    }

    let rideSession: RideRecordingService
    let places: ParkedLocationService
    let rideDeletion: RideDeletion
    let packetCapture: PacketCapture
    let navigation: NavigationServices
    let recentDestinations: RecentDestinations

    @State private var selection = Destination.home
    @State private var placeSearch: PlaceSearchModel
    @State private var isShortRidePromptDeferred = false
    @State private var isLocationProblemPresented = false
    @State private var openedRideID: UUID?
    @State private var openedGarageScreen: GarageDestination?
    // A destination chosen outside the Navigate tab, such as a pinned place on Home; Navigate plans the
    // route and clears it.
    @State private var requestedDestination: NavigationDestination?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @Environment(\.scenePhase) private var scenePhase
    @Environment(NotificationService.self) private var notifications: NotificationService?
    @Environment(LiveActivityController.self) private var liveActivity: LiveActivityController?
    @Environment(WidgetActionHandler.self) private var widgetActions: WidgetActionHandler?
    @Environment(\.openURL) private var openURL

    @Query private var bikes: [Bike]

    init(
        rideSession: RideRecordingService,
        places: ParkedLocationService,
        rideDeletion: RideDeletion,
        packetCapture: PacketCapture,
        navigation: NavigationServices,
        recentDestinations: RecentDestinations
    ) {
        self.rideSession = rideSession
        self.places = places
        self.rideDeletion = rideDeletion
        self.packetCapture = packetCapture
        self.navigation = navigation
        self.recentDestinations = recentDestinations
        _placeSearch = State(initialValue: PlaceSearchModel(service: navigation.placeSearch))
    }

    private var isShortRidePromptPresented: Binding<Bool> {
        Binding {
            rideSession.pendingShortRide != nil && scenePhase == .active && !rideSession.isRideScreenPresented && !isShortRidePromptDeferred
        } set: { isPresented in
            if !isPresented {
                isShortRidePromptDeferred = true
            }
        }
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView(session: rideSession, openTab: { selection = $0 }, openRoute: openRoute, openFuelLog: { openGarage(.fuel) })
            }
            Tab("Rides", systemImage: "road.lanes", value: .rides) {
                RidesView(openedRideID: $openedRideID)
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView(session: rideSession, packetCapture: packetCapture, openGarage: { selection = .garage })
            }
            Tab("Garage", systemImage: "wrench.and.screwdriver", value: .garage) {
                GarageScreen(opened: $openedGarageScreen)
            }
            Tab("Navigate", systemImage: "arrow.triangle.turn.up.right.diamond", value: .navigate, role: .search) {
                NavigateView(
                    places: places,
                    services: navigation,
                    recents: recentDestinations,
                    search: placeSearch,
                    requestedDestination: $requestedDestination
                )
            }
        }
    }

    private func open(_ route: AppRoute) {
        switch route {
        case .ride(let id):
            selection = .rides
            openedRideID = id
        case .document(let id):
            openGarage(.document(id))
        case .service:
            openGarage(.service)
        }
    }

    private func openGarage(_ destination: GarageDestination) {
        openedGarageScreen = destination
        selection = .garage
    }

    private func open(_ request: WidgetActionHandler.Request) {
        switch request {
        case .navigate(let destination):
            rideSession.isRideScreenPresented = false
            openRoute(to: destination)
        case .places:
            rideSession.isRideScreenPresented = false
            selection = .navigate
        case .locationProblem:
            isLocationProblemPresented = true
        }
    }

    private func openRoute(to destination: NavigationDestination) {
        requestedDestination = destination
        selection = .navigate
    }

    var body: some View {
        @Bindable var rideSession = rideSession

        tabs
        .tabBarMinimizeBehavior(.onScrollDown)
        .onOpenURL { url in
            if let link = WidgetActionLink(url) {
                widgetActions?.open(link)
                return
            }
            guard let id = RideActivityLink.rideID(from: url) else { return }
            open(.ride(id))
        }
        .onChange(of: notifications?.openedRoute, initial: true) { _, route in
            guard let route else { return }
            notifications?.openedRoute = nil
            // The ride screen covers the tabs; a ride in progress keeps recording in the accessory.
            rideSession.isRideScreenPresented = false
            open(route)
        }
        .onChange(of: widgetActions?.request, initial: true) { _, request in
            guard let request else { return }
            widgetActions?.request = nil
            open(request)
        }
        .onChange(of: bikes.displayName) { _, name in
            liveActivity?.bikeRenamed(name)
        }
        .sensoryFeedback(trigger: rideSession.activeRide?.id) { old, new in
            guard isHapticsEnabled else { return nil }
            if old == nil, new != nil, rideSession.activeRide?.kind == .sortie { return .start }
            if old != nil, new == nil { return .stop }
            return nil
        }
        .sensoryFeedback(trigger: rideSession.lastSavedRideID) { _, new in
            isHapticsEnabled && new != nil ? .success : nil
        }
        .rideAccessory(rideSession, deletion: rideDeletion)
        .environment(rideDeletion)
        .fullScreenCover(isPresented: $rideSession.isRideScreenPresented) {
            RideScreen(session: rideSession) {
                rideSession.isRideScreenPresented = false
                selection = .navigate
            }
        }
        .alert("Short ride", isPresented: isShortRidePromptPresented, presenting: rideSession.pendingShortRide) { _ in
            Button("Save anyway") { rideSession.resolvePendingShortRide(saving: true) }
            Button("Discard ride", role: .destructive) { rideSession.resolvePendingShortRide(saving: false) }
            Button("Decide later", role: .cancel) {}
        } message: { pending in
            Text(shortRideMessage(for: pending))
        }
        .alert("Sortie not started", isPresented: $isLocationProblemPresented) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Kestrel can't use your location. Allow location access in Settings, then start the sortie again.")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                rideDeletion.commit()
            }
            if phase == .active {
                isShortRidePromptDeferred = false
            }
        }
        .onChange(of: rideSession.pendingShortRide?.ride.id) {
            isShortRidePromptDeferred = false
        }
        .onChange(of: rideSession.discardedRide?.ride.id) { _, id in
            if id != nil {
                rideDeletion.commit()
                AccessibilityNotification.Announcement("Ride discarded. Undo is available for a few seconds.").post()
            }
        }
        .onChange(of: rideDeletion.pending?.id) { _, id in
            if id != nil {
                rideSession.forgetDiscardedRide()
                AccessibilityNotification.Announcement("Ride deleted. Undo is available for a few seconds.").post()
            }
        }
        .task(id: rideDeletion.pending?.id) {
            guard let pending = rideDeletion.pending else { return }
            try? await Task.sleep(for: .seconds(max(pending.expiresAt.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            rideDeletion.tick(at: .now)
        }
        .demoBanner()
    }

    private func shortRideMessage(for pending: RideRecordingService.PendingShortRide) -> String {
        let distance = RideRecordingService.ActiveRide.formattedDistance(pending.ride.distance)
        let time = pending.ride.startDate.formatted(date: .omitted, time: .shortened)
        let cause = switch pending.reason {
        case .disconnected: "your bike disconnected"
        case .stopped: "you stopped moving"
        case .rider: "you ended it outside the app"
        }
        return "Your \(distance) ride from \(time) ended when \(cause). Save it anyway or discard it?"
    }
}

private struct RideAccessory: View {
    let session: RideRecordingService
    let deletion: RideDeletion

    var body: some View {
        if deletion.pending != nil {
            UndoBar(message: "Ride deleted", hint: "Puts the ride back in Rides", undo: deletion.undo)
        } else if let discarded = session.discardedRide {
            UndoBar(
                message: discarded.ride.kind == .sortie ? "Sortie discarded" : "Ride discarded",
                hint: "Saves the ride to Rides",
                undo: session.undoDiscard
            )
        } else if let ride = session.activeRide {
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

private struct UndoBar: View {
    let message: String
    let hint: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .accessibilityHidden(true)
            Text(message)
            Spacer(minLength: 8)
            Button("Undo", action: undo)
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityHint(hint)
        }
        .font(.kestrelLabelEmphasized)
        .foregroundStyle(Color.bone)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
    }
}

private extension View {
    @ViewBuilder
    func rideAccessory(_ session: RideRecordingService, deletion: RideDeletion) -> some View {
        if #available(iOS 26.1, *) {
            let showsUndo = deletion.pending != nil || session.discardedRide != nil
            tabViewBottomAccessory(isEnabled: showsUndo || (session.activeRide != nil && !session.isRideScreenPresented)) {
                RideAccessory(session: session, deletion: deletion)
            }
        } else {
            self
        }
    }
}

#if DEBUG
#Preview(traits: .seededData) {
    @Previewable @Environment(\.modelContext) var modelContext
    let bikeService = MockBikeService()
    let locationProvider = CoreLocationProvider()
    let session = RideRecordingService(bikeService: bikeService, locationProvider: locationProvider, modelContext: modelContext)
    let places = ParkedLocationService(bikeService: bikeService, locationProvider: locationProvider, geocoder: MapKitPlaceGeocoder(), modelContext: modelContext)
    RootTabView(
        rideSession: session,
        places: places,
        rideDeletion: RideDeletion(modelContext: modelContext),
        packetCapture: PacketCapture(bikeService: bikeService),
        navigation: .fake(.route),
        recentDestinations: RecentDestinations(defaults: UserDefaults(suiteName: "preview.navigate") ?? .standard)
    )
    .environment(NavigationSession())
    .preferredColorScheme(.dark)
        .task {
            bikeService.start()
            async let recording: Void = session.run()
            async let parking: Void = places.run()
            _ = await (recording, parking)
        }
}
#endif
