import NavKit
import SwiftUI

// Stands in for the navigation screen until 5.3 replaces it; shows the guidance engine's live values.
struct NavigationPlaceholderView: View {
    let destination: NavigationDestination
    let route: Route
    let guidance: GuidanceEngine?
    let end: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            Text("Navigation")
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)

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
            .kestrelBox()
            .accessibilityElement(children: .combine)

            if let state = guidance?.state {
                maneuverBox(state)
            }

            CompactStatBox(title: "Remaining distance") {
                Text(guidance.map { RideRecordingService.ActiveRide.formattedDistance($0.state.remainingDistance) } ?? route.formattedDistance)
                    .contentTransition(.numericText())
            }
            .fixedSize(horizontal: false, vertical: true)
            CompactStatBox(title: "Remaining time") {
                Text(guidance.map { Route.formattedTravelTime($0.state.remainingTime) } ?? route.formattedTravelTime)
                    .contentTransition(.numericText())
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Button("End navigation", action: end)
                .buttonStyle(.kestrelLight)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.background)
    }

    private func maneuverBox(_ state: GuidanceState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let next = state.nextManeuver {
                Text(RideRecordingService.ActiveRide.formattedDistance(next.distance))
                    .font(.kestrelLabelEmphasized)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(next.maneuver.instruction.isEmpty ? next.maneuver.type.title : next.maneuver.instruction)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .lineLimit(2)
            }
            if let status = state.status.title {
                Text(status)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(state.nextManeuver == nil ? Color.bone : Color.boneSecondary)
            }
        }
        .kestrelBox()
        .accessibilityElement(children: .combine)
    }
}

extension RouteStatus {
    var title: String? {
        switch self {
        case .onRoute: nil
        case .offRoute: "Off route"
        case .rerouting: "Rerouting"
        case .rerouteFailed: "Reroute failed"
        case .arrived: "Arrived"
        }
    }
}

extension ManeuverType {
    var title: String {
        switch self {
        case .depart: "Depart"
        case .continue: "Continue"
        case .slightRight: "Slight right"
        case .right: "Right"
        case .sharpRight: "Sharp right"
        case .slightLeft: "Slight left"
        case .left: "Left"
        case .sharpLeft: "Sharp left"
        case .uTurn: "U-turn"
        case .arrive: "Arrive"
        }
    }
}

#Preview {
    @Previewable @State var guidance: GuidanceEngine = {
        let fixture = RouteFixtures.shortThenLong
        let engine = GuidanceEngine(route: fixture.route, destination: fixture.destination.coordinate, routeProvider: FakeRouteProvider())
        engine.start(with: SimulatedLocationProvider(route: fixture.route, options: RouteReplay.Options(startOffset: 300)))
        return engine
    }()
    NavigationPlaceholderView(
        destination: RouteFixtures.shortThenLong.destination,
        route: guidance.route,
        guidance: guidance
    ) {}
    .preferredColorScheme(.dark)
}
