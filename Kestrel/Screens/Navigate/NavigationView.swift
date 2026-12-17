import MapKit
import NavKit
import SwiftUI

enum RerouteRetry: Hashable {
    case idle
    case retrying
    case failed(RouteError)
}

// The active navigation screen. It only displays the guidance engine's state; it never computes guidance.
struct NavigationView: View {
    let destination: NavigationDestination
    let route: Route
    let state: GuidanceState
    var voice: VoiceGuide?
    var rerouteRetry = RerouteRetry.idle
    var isLocationDenied = false
    var simulation: SimulatedLocationProvider?
    let end: () -> Void
    let retry: () -> Void

    @AppStorage(SettingsKeys.voiceGuidance) private var voiceGuidance = true
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isDemoMode) private var isDemoMode

    @State private var cameraPosition = MapCameraPosition.automatic
    @State private var camera = NavigationCameraState()
    @State private var geometry: RouteGeometry
    @State private var mapHeading = 0.0

    init(
        destination: NavigationDestination,
        route: Route,
        state: GuidanceState,
        voice: VoiceGuide? = nil,
        rerouteRetry: RerouteRetry = .idle,
        isLocationDenied: Bool = false,
        simulation: SimulatedLocationProvider? = nil,
        end: @escaping () -> Void,
        retry: @escaping () -> Void
    ) {
        self.destination = destination
        self.route = route
        self.state = state
        self.voice = voice
        self.rerouteRetry = rerouteRetry
        self.isLocationDenied = isLocationDenied
        self.simulation = simulation
        self.end = end
        self.retry = retry
        _geometry = State(initialValue: RouteGeometry(coordinates: route.coordinates))
    }

    var body: some View {
        map
            .safeAreaInset(edge: .top) {
                controls
            }
            .safeAreaInset(edge: .bottom) {
                bottom
            }
            .onChange(of: route.id) {
                geometry = RouteGeometry(coordinates: route.coordinates)
                if camera.isOverview {
                    showOverview(animated: true)
                }
            }
            .onChange(of: state, initial: true) {
                if camera.isFollowing {
                    follow(animation: .linear(duration: NavigationCamera.followAnimationDuration))
                }
            }
            .onChange(of: camera.mode) { _, mode in
                switch mode {
                case .following: follow(animation: reduceMotion ? nil : .smooth)
                case .overview: showOverview(animated: !reduceMotion)
                case .browsing: break
                }
            }
            .task(id: camera.overviewActivity) {
                guard camera.isOverview else { return }
                let activity = camera.overviewActivity
                try? await Task.sleep(for: NavigationCamera.overviewTimeout)
                guard !Task.isCancelled else { return }
                camera.overviewTimedOut(activity: activity)
            }
            .sensoryFeedback(trigger: state.status) { old, new in
                guard isHapticsEnabled, old != new else { return nil }
                switch new {
                case .arrived: return .success
                case .rerouteFailed: return .error
                default: return nil
                }
            }
            .sensoryFeedback(trigger: rerouteRetry) { _, new in
                guard isHapticsEnabled, case .failed = new else { return nil }
                return .error
            }
    }

    // MARK: Map

    private var map: some View {
        Map(position: $cameraPosition) {
            MapPolyline(coordinates: NavigationCamera.remainingCoordinates(of: geometry, from: state.distanceAlongRoute).map(\.locationCoordinate))
                .stroke(Color.bone, lineWidth: 6)
            Marker(destination.name, systemImage: "mappin", coordinate: destination.coordinate.locationCoordinate)
                .tint(Color.bone)
            if let rider = state.snappedCoordinate {
                Annotation("Your position", coordinate: rider.locationCoordinate, anchor: .center) {
                    Image(systemName: "location.north.circle.fill")
                        .font(.largeTitle)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.bone)
                        .rotationEffect(.degrees(riderHeading - mapHeading))
                        .accessibilityHidden(true)
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {}
        .onMapCameraChange(frequency: .continuous) { context in
            mapHeading = context.camera.heading
        }
        .onMapCameraChange(frequency: .onEnd) {
            if cameraPosition.positionedByUser {
                camera.userMovedMap()
            }
        }
        .onChange(of: cameraPosition.positionedByUser) { _, byUser in
            if byUser {
                camera.userMovedMap()
            }
        }
    }

    private var riderHeading: Double {
        NavigationCamera.heading(on: geometry, at: state.distanceAlongRoute) ?? 0
    }

    private func follow(animation: Animation?) {
        guard let mapCamera = NavigationCamera.camera(for: state, on: geometry) else { return }
        withAnimation(animation) {
            cameraPosition = .camera(mapCamera)
        }
    }

    private func showOverview(animated: Bool) {
        let remaining = NavigationCamera.remainingCoordinates(of: geometry, from: state.distanceAlongRoute)
        guard let rect = NavigationCamera.overviewRect(of: remaining) else { return }
        withAnimation(animated ? .smooth : nil) {
            cameraPosition = .rect(rect)
        }
    }

    // MARK: Floating controls

    private var controls: some View {
        let spacing = BentoGrid.spacing
        return GlassEffectContainer(spacing: spacing) {
            ManeuverBanner(content: bannerContent)
                .overlay(alignment: .bottomTrailing) {
                    NavigationMapButtons(
                        showsRecenter: camera.showsRecenter,
                        isOverview: camera.isOverview,
                        isVoiceAvailable: voiceGuidance,
                        isMuted: voice?.isMuted ?? false,
                        recenter: { camera.recenter() },
                        toggleOverview: { camera.toggleOverview() },
                        toggleMute: { voice?.isMuted.toggle() }
                    )
                    .alignmentGuide(.bottom) { $0[.top] - spacing }
                }
        }
        .padding(.horizontal, 16)
    }

    private var bannerContent: ManeuverBanner.Content {
        if rerouteRetry == .retrying {
            return .findingRoute
        }
        switch state.status {
        case .arrived:
            return .arrived(destinationName: destination.name)
        case .offRoute, .rerouting:
            return .rerouting
        case .rerouteFailed:
            return .offRoute
        case .onRoute:
            guard let next = state.nextManeuver else { return .locating }
            return .maneuver(next: next, following: state.followingManeuver)
        }
    }

    // MARK: Bottom

    private var bottom: some View {
        VStack(spacing: BentoGrid.spacing) {
            if isLocationDenied {
                LocationNote(
                    title: "Navigation needs location",
                    message: "Guidance is paused at your last position. Allow location access to carry on."
                )
                .padding(.horizontal, 16)
            }
            if let simulation, !isDemoMode {
                SimulationControls(provider: simulation, spokenLine: voice?.lastSpokenLine)
                    .padding(.horizontal, 16)
            }
            NavigationBottomPanel(destination: destination, content: panelContent, end: end, retry: retry)
        }
    }

    private var panelContent: NavigationBottomPanel.Content {
        if state.status == .arrived {
            return .arrived
        }
        if rerouteRetry == .retrying {
            return .rerouteFailed(nil, isRetrying: true)
        }
        if state.status == .rerouteFailed {
            guard case .failed(let error) = rerouteRetry else { return .rerouteFailed(nil, isRetrying: false) }
            return .rerouteFailed(error, isRetrying: false)
        }
        return .progress(arrival: state.estimatedArrival, remainingTime: state.remainingTime, remainingDistance: state.remainingDistance)
    }
}

// Developer-only: shown when the route is ridden by the simulated location provider.
private struct SimulationControls: View {
    static let deviation = 120.0

    let provider: SimulatedLocationProvider
    let spokenLine: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "waveform")
                    .foregroundStyle(Color.boneSecondary)
                    .accessibilityHidden(true)
                Text(spokenLine ?? "Nothing spoken yet")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(spokenLine == nil ? Color.boneSecondary : Color.bone)
                    .lineLimit(2)
                    .accessibilityLabel("Last spoken: \(spokenLine ?? "nothing yet")")
            }
            HStack(spacing: 10) {
                chip(provider.replay.isDeviating ? "Return to route" : "Leave route") {
                    if provider.replay.isDeviating {
                        provider.returnToRoute()
                    } else {
                        provider.deviate(by: Self.deviation, to: .right)
                    }
                }
                chip(provider.isPaused ? "Resume" : "Pause") {
                    if provider.isPaused {
                        provider.resume()
                    } else {
                        provider.pause()
                    }
                }
                chip("\(Int(provider.playbackRate))x") {
                    let rates = SimulatedLocationProvider.playbackRates
                    let index = rates.firstIndex(of: provider.playbackRate) ?? 0
                    provider.playbackRate = rates[(index + 1) % rates.count]
                }
                .accessibilityLabel("Playback speed \(Int(provider.playbackRate)) times")
            }
        }
        .kestrelBox(cornerRadius: KestrelRadius.listRow, padding: 14)
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Chip {
                Text(title)
                    .font(.kestrelLabelEmphasized)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Previews

#if DEBUG
enum NavigationPreviewData {
    static let longStreet = RouteFixtures.make(
        id: "longStreet",
        name: "Long street name",
        summary: "",
        legs: [
            RouteFixtures.Leg("Head north on Fixture Road", streetName: "Fixture Road", pieces: [.straight(bearing: 0, length: 900)]),
            RouteFixtures.Leg(
                "Turn right onto Chhatrapati Shivaji Maharaj Road",
                streetName: "Chhatrapati Shivaji Maharaj Road, Deccan Gymkhana",
                pieces: [.straight(bearing: 90, length: 200)]
            ),
            RouteFixtures.Leg("Turn left onto MG Rd", streetName: "MG Rd", pieces: [.straight(bearing: 0, length: 600)]),
        ]
    )

    @MainActor
    static func state(_ fixture: RouteFixture, at along: Double, status: RouteStatus? = nil) -> GuidanceState {
        let engine = GuidanceEngine(route: fixture.route, destination: fixture.destination.coordinate, routeProvider: FakeRouteProvider())
        var replay = RouteReplay(route: fixture.route, options: RouteReplay.Options(startOffset: max(along - 10, 0)), startDate: .now)
        for _ in 0..<2 {
            if let sample = replay.nextSample() {
                engine.ingest(sample)
            }
        }
        var state = engine.state
        if let status {
            state.status = status
            if status == .arrived {
                state.nextManeuver = nil
                state.followingManeuver = nil
            }
        }
        return state
    }
}

private struct NavigationPreview: View {
    let fixture: RouteFixture
    let along: Double
    var status: RouteStatus?
    var rerouteRetry = RerouteRetry.idle
    var colorScheme = ColorScheme.dark

    var body: some View {
        NavigationView(
            destination: fixture.destination,
            route: fixture.route,
            state: NavigationPreviewData.state(fixture, at: along, status: status),
            rerouteRetry: rerouteRetry,
            end: {},
            retry: {}
        )
        .preferredColorScheme(colorScheme)
    }
}

#Preview("Far from a turn") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 100)
}

#Preview("Approaching a turn") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 1000)
}

#Preview("Maneuver now") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 1192)
}

#Preview("Roundabout") {
    NavigationPreview(fixture: RouteFixtures.roundabout, along: 650)
}

#Preview("Then, short step") {
    NavigationPreview(fixture: RouteFixtures.shortThenLong, along: 450)
}

#Preview("Off route") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 600, status: .offRoute)
}

#Preview("Rerouting") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 600, status: .rerouting)
}

#Preview("Reroute failed") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 600, status: .rerouteFailed)
}

#Preview("Retry failed") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 600, status: .rerouteFailed, rerouteRetry: .failed(.offline))
}

#Preview("Arrived") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 2000, status: .arrived)
}

#Preview("Long street name") {
    NavigationPreview(fixture: NavigationPreviewData.longStreet, along: 700)
}

#Preview("Short street name") {
    NavigationPreview(fixture: NavigationPreviewData.longStreet, along: 1000)
}

#Preview("Largest Dynamic Type") {
    NavigationPreview(fixture: NavigationPreviewData.longStreet, along: 700)
        .dynamicTypeSize(.accessibility5)
}

#Preview("Light") {
    NavigationPreview(fixture: RouteFixtures.oneRightTurn, along: 1000, colorScheme: .light)
}
#endif
