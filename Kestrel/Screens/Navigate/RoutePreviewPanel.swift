import NavKit
import SwiftUI

struct RoutePreviewPanel: View {
    let destination: NavigationDestination
    let phase: RoutePlanner.Phase
    let route: Route?
    @Binding var options: RouteOptions
    let isPinned: Bool
    let isPinning: Bool
    let pin: () -> Void
    let close: () -> Void
    let retry: () -> Void
    let start: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: BentoGrid.spacing) {
            VStack(alignment: .leading, spacing: 14) {
                header
                status
                VStack(spacing: 0) {
                    SettingsToggle("Avoid tolls", isOn: $options.avoidTolls)
                    SettingsToggle("Avoid highways", isOn: $options.avoidHighways)
                }
                .font(.kestrelLabel)
            }
            .kestrelBox()

            if phase == .loaded, route != nil {
                Button(action: start) {
                    Label("Start", systemImage: "location.fill")
                        .font(.kestrelLabelEmphasized)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.kestrelLightBox)
                .accessibilityHint("Starts navigation to \(destination.name)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, BentoGrid.spacing)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(destination.name)
                    .font(.kestrelLabelEmphasized)
                    .lineLimit(2)
                if let address = destination.address, !address.isEmpty {
                    Text(address)
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                        .lineLimit(2)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if !isPinned {
                Button(action: pin) {
                    Chip {
                        if isPinning {
                            ProgressView()
                                .tint(Color.bone)
                                .accessibilityLabel("Pinning")
                        } else {
                            Label("Pin", systemImage: "mappin")
                                .font(.kestrelLabelEmphasized)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(isPinning)
                .accessibilityLabel("Pin \(destination.name)")
                .accessibilityHint("Saves this place to Places")
            }
            Button(action: close) {
                Chip {
                    Image(systemName: "xmark")
                        .font(.kestrelLabelEmphasized)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close route")
        }
    }

    @ViewBuilder
    private var status: some View {
        switch phase {
        case .idle, .loading:
            HStack(spacing: 10) {
                ProgressView()
                    .tint(Color.bone)
                Text("Finding a route")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .accessibilityElement(children: .combine)
        case .loaded:
            if let route {
                RouteSummary(route: route)
            }
        case .failed(let error):
            unavailable(error.title, systemImage: error.systemImage, message: error.message) {
                retryButton
            }
        case .needsLocation:
            unavailable(
                "Location needed",
                systemImage: "location.slash",
                message: "Route start needs your location. Allow location access for Kestrel in Settings."
            ) {
                HStack(spacing: 10) {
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
                    retryButton
                }
            }
        }
    }

    private var retryButton: some View {
        Button(action: retry) {
            Chip {
                Text("Try again")
                    .font(.kestrelLabelEmphasized)
            }
        }
        .buttonStyle(.plain)
    }

    private func unavailable<Actions: View>(_ title: String, systemImage: String, message: String, @ViewBuilder actions: () -> Actions) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        } actions: {
            actions()
        }
        .foregroundStyle(Color.bone, Color.boneSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct RouteSummary: View {
    let route: Route

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 10) {
                SummaryTile("Travel", value: route.formattedTravelTime)
                SummaryTile("Arrive", value: route.arrivalDate(departingAt: context.date).formatted(date: .omitted, time: .shortened))
                SummaryTile("Distance", value: route.formattedDistance)
            }
        }
    }
}

struct SummaryTile: View {
    let title: String
    let value: String

    init(_ title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        Chip {
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.kestrelTileNumber())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                Text(title)
                    .font(.kestrelCaption)
                    .foregroundStyle(Color.boneSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

extension Route {
    var formattedDistance: String {
        RideRecordingService.ActiveRide.formattedDistance(distance)
    }

    var formattedTravelTime: String {
        Self.formattedTravelTime(expectedTravelTime)
    }

    static func formattedTravelTime(_ time: TimeInterval) -> String {
        Duration.seconds(max(time, 60)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

extension RouteError {
    var title: String {
        switch self {
        case .noRoute: "No route found"
        case .offline: "You're offline"
        case .throttled: "Too many requests"
        case .cancelled, .unknown: "Route unavailable"
        }
    }

    var systemImage: String {
        switch self {
        case .noRoute: "point.topleft.down.to.point.bottomright.curvepath"
        case .offline: "wifi.slash"
        case .throttled: "hourglass"
        case .cancelled, .unknown: "exclamationmark.triangle"
        }
    }

    var message: String {
        switch self {
        case .noRoute: "Apple Maps has no road route to this place."
        case .offline: "Routes need an internet connection. Check your connection and try again."
        case .throttled: "Apple Maps is limiting route requests. Wait a minute, then try again."
        case .cancelled, .unknown: "Kestrel couldn't get a route. Try again."
        }
    }
}

#Preview("Loaded") {
    @Previewable @State var options = RouteOptions()
    let destination = NavigationDestination(name: "Sinhagad Fort", address: "Sinhagad Ghat Road, Pune", coordinate: GeoCoordinate(latitude: 18.3663, longitude: 73.7559))
    RoutePreviewPanel(
        destination: destination,
        phase: .loaded,
        route: FakeRouteProvider.route(from: NavigationServices.fakeOrigin, to: destination.coordinate, options: options),
        options: $options,
        isPinned: false,
        isPinning: false,
        pin: {}, close: {}, retry: {}, start: {}
    )
    .frame(maxHeight: .infinity, alignment: .bottom)
    .background(Color.background)
    .preferredColorScheme(.dark)
}

#Preview("States") {
    @Previewable @State var options = RouteOptions()
    let destination = NavigationDestination(name: "Sinhagad Fort", coordinate: GeoCoordinate(latitude: 18.3663, longitude: 73.7559))
    ScrollView {
        ForEach([RoutePlanner.Phase.loading, .failed(.noRoute), .failed(.offline), .failed(.throttled), .needsLocation], id: \.self) { phase in
            RoutePreviewPanel(destination: destination, phase: phase, route: nil, options: $options, isPinned: true, isPinning: false, pin: {}, close: {}, retry: {}, start: {})
        }
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}
