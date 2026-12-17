import BikeKit
import MapKit
import NavKit
import SwiftData
import SwiftUI

struct NavigateView: View {
    let places: ParkedLocationService
    let services: NavigationServices
    let recents: RecentDestinations
    @Bindable var search: PlaceSearchModel
    @Binding var requestedDestination: NavigationDestination?

    static let routePadding = 0.2
    static let destinationDistance: CLLocationDistance = 3000
    static let droppedPinName = "Dropped pin"

    @Query(sort: [SortDescriptor(\Place.sortOrder), SortDescriptor(\Place.createdAt)]) private var allPlaces: [Place]

    @Environment(NavigationSession.self) private var session
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isDemoMode) private var isDemoMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(SettingsKeys.avoidsTolls) private var avoidsTolls = false
    @AppStorage(SettingsKeys.avoidsHighways) private var avoidsHighways = false
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var planner: RoutePlanner
    @State private var cameraPosition = MapCameraPosition.userLocation(fallback: .automatic)
    @State private var isLocationDenied = false
    @State private var isPlaceUnavailable = false
    @State private var isPinning = false
    @State private var pinnedPlaceID: UUID?
    @State private var navigationStarts = 0
    @State private var isSearchPresented = false
    @State private var voice: VoiceGuide?
    @Environment(WatchSyncService.self) private var watchSync: WatchSyncService?
    @State private var simulatedLocations: SimulatedLocationProvider?
    @State private var rerouteRetry = RerouteRetry.idle
    @State private var idleTimerWasDisabled: Bool?

    init(
        places: ParkedLocationService,
        services: NavigationServices,
        recents: RecentDestinations,
        search: PlaceSearchModel,
        requestedDestination: Binding<NavigationDestination?> = .constant(nil)
    ) {
        self.places = places
        self.services = services
        self.recents = recents
        _search = Bindable(search)
        _requestedDestination = requestedDestination
        _planner = State(initialValue: RoutePlanner(provider: services.routeProvider, origin: services.currentLocation))
    }

    var body: some View {
        NavigationStack {
            Group {
                if session.isActive, let destination = session.destination, let guidance = session.guidance {
                    NavigationView(
                        destination: destination,
                        route: guidance.route,
                        state: guidance.state,
                        voice: voice,
                        rerouteRetry: rerouteRetry,
                        isLocationDenied: isLocationDenied,
                        simulation: simulatedLocations,
                        end: endNavigation,
                        retry: retryRoute
                    )
                } else {
                    map
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear {
            services.requestLocationAuthorization()
            refreshLocationAccess()
        }
        .task {
            search.center = await services.currentLocation()
        }
        .onChange(of: requestedDestination, initial: true) { _, destination in
            // While guiding, the current route stays; setDestination ignores the request.
            guard let destination else { return }
            requestedDestination = nil
            setDestination(destination)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshLocationAccess()
            }
        }
        .onChange(of: planner.route?.id) {
            syncSession()
            if let route = planner.route {
                fit(route)
            }
        }
        .onChange(of: planner.destination) {
            syncSession()
        }
        .onChange(of: session.state) { _, state in
            // Navigation can also be ended from the Live Activity, outside this screen.
            if state == .ended, voice != nil {
                finishNavigation()
            }
        }
        .onChange(of: session.guidance?.state.status) { _, status in
            if status != .rerouteFailed, case .failed = rerouteRetry {
                rerouteRetry = .idle
            }
        }
        .sensoryFeedback(trigger: navigationStarts) { _, _ in
            isHapticsEnabled ? .impact(flexibility: .rigid) : nil
        }
        .sensoryFeedback(trigger: planner.phase) { _, phase in
            guard isHapticsEnabled, case .failed = phase else { return nil }
            return .error
        }
        .sensoryFeedback(trigger: pinnedPlaceID) { _, new in
            isHapticsEnabled && new != nil ? .impact(weight: .medium) : nil
        }
        .alert("Place unavailable", isPresented: $isPlaceUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Kestrel couldn't open this place. Check your connection and try again.")
        }
    }

    private var map: some View {
        PlacesView(
            places: places,
            cameraPosition: $cameraPosition,
            destination: planner.destination,
            route: planner.route,
            go: { setDestination($0.destination) },
            chooseMapPoint: chooseMapPoint
        )
        .safeAreaInset(edge: .bottom) {
            bottomPanel
        }
        .overlay {
            if isSearchPresented {
                NavigateSearchList(
                    search: search,
                    pinned: allPlaces.pinned,
                    recents: recents.destinations,
                    choosePlace: { setDestination($0.destination) },
                    chooseSuggestion: choose,
                    chooseRecent: setDestination
                )
            }
        }
        .safeAreaInset(edge: .top) {
            NavigateSearchField(text: $search.query, isPresented: $isSearchPresented) {
                if let first = search.suggestions.first {
                    choose(first)
                }
            }
        }
    }

    @ViewBuilder
    private var bottomPanel: some View {
        if let destination = planner.destination {
            RoutePreviewPanel(
                destination: destination,
                phase: planner.phase,
                route: planner.route,
                options: $planner.options,
                isPinned: allPlaces.matching(destination) != nil,
                isPinning: isPinning,
                pin: pinDestination,
                close: closeRoute,
                retry: planner.retry,
                start: startNavigation
            )
        } else if isDemoMode {
            GarageLine("Places and routes here are samples. Your location, Apple Maps search and walking directions are not available in demo.")
                .kestrelBox(cornerRadius: KestrelRadius.listRow, padding: 14)
                .padding(.horizontal, 16)
                .padding(.bottom, BentoGrid.spacing)
        } else if isLocationDenied {
            LocationNote()
                .padding(.horizontal, 16)
                .padding(.bottom, BentoGrid.spacing)
        }
    }

    private func refreshLocationAccess() {
        isLocationDenied = services.isLocationDenied()
    }

    private func choose(_ suggestion: PlaceSuggestion) {
        Task {
            do {
                let place = try await search.resolve(suggestion)
                setDestination(NavigationDestination(name: place.name, address: place.address, coordinate: place.coordinate))
            } catch is CancellationError {
                return
            } catch {
                isPlaceUnavailable = true
            }
        }
    }

    private func chooseMapPoint(_ coordinate: GeoCoordinate) {
        let address = PlaceNaming.fallbackName(latitude: coordinate.latitude, longitude: coordinate.longitude)
        setDestination(NavigationDestination(name: Self.droppedPinName, address: address, coordinate: coordinate))
        Task {
            if let name = await services.placeName(coordinate), planner.destination?.coordinate == coordinate {
                planner.rename(destinationTo: name)
            }
        }
    }

    private func setDestination(_ destination: NavigationDestination) {
        guard !session.isActive else { return }
        isSearchPresented = false
        search.query = ""
        planner.plan(to: destination, options: RouteOptions(avoidTolls: avoidsTolls, avoidHighways: avoidsHighways))
        withAnimation(reduceMotion ? nil : .smooth) {
            cameraPosition = .camera(MapCamera(centerCoordinate: destination.coordinate.locationCoordinate, distance: Self.destinationDistance))
        }
    }

    private func fit(_ route: Route) {
        let rect = route.coordinates
            .map { MKMapRect(origin: MKMapPoint($0.locationCoordinate), size: MKMapSize()) }
            .reduce(MKMapRect.null) { $0.union($1) }
        guard !rect.isNull else { return }
        let padded = rect.insetBy(dx: -rect.width * Self.routePadding, dy: -rect.height * Self.routePadding)
        withAnimation(reduceMotion ? nil : .smooth) {
            cameraPosition = .rect(padded)
        }
    }

    private func syncSession() {
        if planner.destination != nil {
            session.preview(planner.route, to: planner.destination, options: planner.options)
        } else if session.state == .preview {
            session.preview(nil, to: nil)
        }
    }

    private func pinDestination() {
        guard let destination = planner.destination else { return }
        isPinning = true
        Task {
            if let place = await places.pin(latitude: destination.coordinate.latitude, longitude: destination.coordinate.longitude) {
                if destination.name == Self.droppedPinName {
                    planner.rename(destinationTo: place.name)
                } else {
                    place.name = destination.name
                    try? modelContext.save()
                }
                pinnedPlaceID = place.id
            }
            isPinning = false
        }
    }

    private func closeRoute() {
        planner.clear()
    }

    private func startNavigation() {
        guard let destination = planner.destination, var route = session.route else { return }
        if let fixture = services.fixture {
            session.preview(fixture.route, to: fixture.destination, options: session.options)
            route = fixture.route
        }
        voice = VoiceGuide(synthesizer: SystemSpeechSynthesizer(), defaults: services.defaults)
        watchSync?.voiceGuide = voice
        guard startGuidance(on: route) else { return }
        recents.add(destination)
        navigationStarts += 1
        idleTimerWasDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
    }

    private func startGuidance(on route: Route) -> Bool {
        let locations = services.guidanceLocations(route)
        guard session.start(locations: locations, routeProvider: services.rerouteProvider), let guidance = session.guidance else { return false }
        simulatedLocations = locations as? SimulatedLocationProvider
        voice?.follow(guidance)
        return true
    }

    private func endNavigation() {
        session.end()
        finishNavigation()
    }

    private func finishNavigation() {
        voice?.stop()
        voice = nil
        watchSync?.voiceGuide = nil
        planner.clear()
        simulatedLocations = nil
        rerouteRetry = .idle
        if let idleTimerWasDisabled {
            UIApplication.shared.isIdleTimerDisabled = idleTimerWasDisabled
        }
        idleTimerWasDisabled = nil
    }

    // The engine keeps retrying on its own backoff; this asks the route provider once, now,
    // and restarts guidance on the new route. Ride recording is not touched.
    private func retryRoute() {
        guard rerouteRetry != .retrying, session.isActive, let destination = session.destination else { return }
        rerouteRetry = .retrying
        let options = session.options
        let provider = services.rerouteProvider
        let simulatedOrigin = simulatedLocations?.latestSample?.coordinate
        Task {
            let origin: GeoCoordinate?
            if let simulatedOrigin {
                origin = simulatedOrigin
            } else {
                origin = await services.currentLocation()
            }
            guard let origin else {
                rerouteRetry = .failed(.unknown)
                return
            }
            let route: Route
            do throws(RouteError) {
                guard let first = try await provider.routes(from: origin, to: destination.coordinate, options: options).first else {
                    rerouteRetry = .failed(.noRoute)
                    return
                }
                route = first
            } catch {
                rerouteRetry = .failed(error)
                return
            }
            guard session.isActive, session.destination == destination else { return }
            session.end()
            session.preview(route, to: destination, options: options)
            rerouteRetry = startGuidance(on: route) ? .idle : .failed(.unknown)
        }
    }
}

struct LocationNote: View {
    var title = "Route start needs location"
    var message = "Search still works. Allow location access to get routes from where you are."

    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "location.slash")
                .font(.kestrelLabel)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.kestrelLabelEmphasized)
                Text(message)
                    .font(.kestrelCaption)
                    .foregroundStyle(Color.boneSecondary)
            }
            Spacer(minLength: 8)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Chip {
                    Text("Settings")
                        .font(.kestrelLabelEmphasized)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Kestrel in the Settings app")
        }
        .kestrelBox(cornerRadius: KestrelRadius.listRow)
        .accessibilityElement(children: .contain)
    }
}

#if DEBUG
#Preview("Route", traits: .seededData) {
    @Previewable @Environment(\.modelContext) var modelContext
    @Previewable @State var scenario = NavigationServices.FakeScenario.route
    @Previewable @State var search = PlaceSearchModel(service: FakePlaceSearchService())
    NavigateView(
        places: ParkedLocationService(
            bikeService: MockBikeService(status: .disconnected),
            locationProvider: CoreLocationProvider(),
            geocoder: MapKitPlaceGeocoder(),
            modelContext: modelContext
        ),
        services: .fake(scenario),
        recents: RecentDestinations(defaults: UserDefaults(suiteName: "preview.navigate") ?? .standard),
        search: search
    )
    .id(scenario)
    .environment(NavigationSession())
    .safeAreaInset(edge: .top) {
        Picker("Scenario", selection: $scenario) {
            ForEach(NavigationServices.FakeScenario.allCases) { scenario in
                Text(scenario.rawValue).tag(scenario)
            }
        }
        .pickerStyle(.menu)
    }
    .preferredColorScheme(.dark)
}
#endif
