import NavKit
import SwiftUI

struct NavigationSimulatorView: View {
    enum Source: Hashable {
        case fixture(String)
        case preview
    }

    @Environment(NavigationSession.self) private var session
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var simulator = NavigationSimulator()
    @State private var source = Source.fixture(RouteFixtures.oneRightTurn.id)

    var body: some View {
        List {
            Text("Navigation simulator")
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
                .kestrelListRow()
            Text("Replays a route as a moving rider through the guidance engine. Nothing uses GPS or the network: reroutes come from the fake route provider.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .kestrelListRow(top: 8)

            routeGroup
                .kestrelListRow()
            rideGroup
                .kestrelListRow()
            controls
                .kestrelListRow(top: 12)
            deviationGroup
                .kestrelListRow()
            if let engine = simulator.engine {
                stateGroup(engine)
                    .kestrelListRow()
            }
            eventsTitle
                .kestrelListRow()
            events
            constantsGroup
                .kestrelListRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: simulator.stop)
        .sensoryFeedback(trigger: simulator.isRunning) { _, _ in
            isHapticsEnabled ? .selection : nil
        }
    }

    // MARK: Route and ride settings

    private var selectedRoute: (route: Route, destination: NavigationDestination, summary: String)? {
        switch source {
        case .fixture(let id):
            guard let fixture = RouteFixtures.all.first(where: { $0.id == id }) else { return nil }
            return (fixture.route, fixture.destination, fixture.summary)
        case .preview:
            guard let route = session.route, let destination = session.destination else { return nil }
            return (route, destination, "\(destination.name), \(route.formattedDistance)")
        }
    }

    private var routeGroup: some View {
        SettingsGroup("Route") {
            HStack {
                Text("Route")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Route", selection: $source) {
                    ForEach(RouteFixtures.all) { fixture in
                        Text(fixture.name).tag(Source.fixture(fixture.id))
                    }
                    if session.route != nil, session.destination != nil {
                        Text("Last Navigate preview").tag(Source.preview)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
            .disabled(simulator.isRunning)
            Text(selectedRoute?.summary ?? "Preview a route in Navigate first.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.bottom, 8)
        }
    }

    private var rideGroup: some View {
        SettingsGroup("Ride") {
            Stepper(value: $simulator.speedKmh, in: NavigationSimulator.speedRange, step: NavigationSimulator.speedStep) {
                SettingsRow("Speed") {
                    Text("\(Int(simulator.speedKmh)) km/h")
                        .monospacedDigit()
                }
            }
            .settingsRowHeight()
            Stepper(value: $simulator.startOffset, in: 0...maximumStartOffset, step: NavigationSimulator.startOffsetStep) {
                SettingsRow("Start offset") {
                    Text(RideRecordingService.ActiveRide.formattedDistance(simulator.startOffset))
                        .monospacedDigit()
                }
            }
            .settingsRowHeight()
            .disabled(simulator.isRunning)
            segmented("Playback", selection: $simulator.playbackRate, options: SimulatedLocationProvider.playbackRates) { "\(Int($0))x" }
            segmented("GPS noise", selection: $simulator.noise, options: NavigationSimulator.noiseOptions) { "\(Int($0)) m" }
            segmented("Reported accuracy", selection: $simulator.accuracy, options: NavigationSimulator.accuracyOptions) { "\(Int($0)) m" }
            SettingsToggle("Follow reroutes", isOn: $simulator.followsReroutes)
            HStack {
                Text("Reroute provider")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Reroute provider", selection: $simulator.rerouteBehaviour) {
                    ForEach(NavigationSimulator.RerouteBehaviour.allCases) { behaviour in
                        Text(behaviour.title).tag(behaviour)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
            .disabled(simulator.isRunning)
        }
    }

    private var maximumStartOffset: Double {
        guard let route = selectedRoute?.route else { return 0 }
        let length = RouteGeometry(coordinates: route.coordinates).length
        return max((length / NavigationSimulator.startOffsetStep).rounded(.down) * NavigationSimulator.startOffsetStep, 0)
    }

    private var controls: some View {
        HStack(spacing: BentoGrid.spacing) {
            if simulator.isRunning {
                Button("Stop ride", action: simulator.stop)
                    .buttonStyle(.kestrelLight)
                Button(simulator.provider?.isPaused == true ? "Resume" : "Pause", action: simulator.togglePause)
                    .buttonStyle(.kestrelDark)
            } else {
                Button("Start ride") {
                    guard let selected = selectedRoute else { return }
                    simulator.startOffset = min(simulator.startOffset, maximumStartOffset)
                    simulator.start(route: selected.route, destination: selected.destination)
                }
                .buttonStyle(.kestrelLight)
                .disabled(selectedRoute == nil)
            }
        }
    }

    private var deviationGroup: some View {
        SettingsGroup("Deviation") {
            segmented("Distance", selection: $simulator.deviationDistance, options: NavigationSimulator.deviationOptions) { "\(Int($0)) m" }
            segmented("Side", selection: $simulator.deviationSide, options: RouteReplay.Side.allCases) { $0 == .left ? "Left" : "Right" }
            ActionRow("Leave route", action: simulator.deviate)
                .disabled(!simulator.isRunning)
            ActionRow("Return to route", action: simulator.returnToRoute)
                .disabled(!simulator.isRunning || simulator.provider?.replay.isDeviating != true)
        }
    }

    private func segmented<Option: Hashable>(_ title: String, selection: Binding<Option>, options: [Option], label: @escaping (Option) -> String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(trigger: selection.wrappedValue) { _, _ in
                isHapticsEnabled ? .selection : nil
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: Live output

    private func stateGroup(_ engine: GuidanceEngine) -> some View {
        let state = engine.state
        return SettingsGroup("Guidance state") {
            stateRow("Status", state.status.title ?? "On route")
            stateRow("Along route", distance(state.distanceAlongRoute))
            stateRow("Remaining", distance(state.remainingDistance))
            stateRow("Remaining time", Duration.seconds(state.remainingTime).formatted(.time(pattern: .hourMinuteSecond)))
            stateRow("Arrival", state.estimatedArrival.formatted(date: .omitted, time: .standard))
            stateRow("Step", "\(state.currentStepIndex) of \(max(engine.maneuvers.count - 1, 0))")
            if let next = state.nextManeuver {
                stateRow("Next", maneuverText(next))
                Text(next.maneuver.instruction.isEmpty ? "No instruction text" : next.maneuver.instruction)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .padding(.bottom, 8)
            } else {
                stateRow("Next", "—")
            }
            stateRow("Then", state.followingManeuver.map(maneuverText) ?? "—")
            stateRow("Off route by", state.distanceFromRoute.map(distance) ?? "—")
            stateRow("Speed", state.speed.map { "\(Int(($0 * 3.6).rounded())) km/h" } ?? "—")
            stateRow("Reroute failures", "\(state.rerouteFailures)")
            if let replay = simulator.provider?.replay {
                stateRow("Rider offset", replay.lateralOffset == 0 ? "On the line" : "\(distance(abs(replay.lateralOffset))) \(replay.lateralOffset > 0 ? "right" : "left")")
            }
        }
    }

    private func stateRow(_ title: String, _ value: String) -> some View {
        SettingsRow(title) {
            Text(value)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }

    private func maneuverText(_ upcoming: UpcomingManeuver) -> String {
        let roundabout = upcoming.maneuver.isRoundabout ? " · roundabout" : ""
        return "\(upcoming.maneuver.type.title) · \(upcoming.maneuver.arrow.rawValue) · \(distance(upcoming.distance))\(roundabout)"
    }

    private func distance(_ metres: Double) -> String {
        RideRecordingService.ActiveRide.formattedDistance(metres)
    }

    private var eventsTitle: some View {
        Text("Events")
            .font(.kestrelDetailTitle)
            .textCase(.uppercase)
            .foregroundStyle(Color.bone)
            .padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var events: some View {
        if simulator.log.isEmpty {
            Text("Guidance events appear here, newest first, while a ride runs.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .kestrelListRow()
        } else {
            ForEach(simulator.log) { event in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(event.text)
                        .font(.kestrelLabel)
                    Spacer(minLength: 8)
                    Text(event.date, format: PacketLogRow.timeFormat)
                        .font(.kestrelMeta)
                        .monospacedDigit()
                        .foregroundStyle(Color.boneSecondary)
                }
                .kestrelBox(cornerRadius: KestrelRadius.listRow)
                .accessibilityElement(children: .combine)
                .kestrelListRow()
            }
        }
    }

    private var constantsGroup: some View {
        SettingsGroup("Engine constants") {
            ForEach(GuidanceConfiguration.standard.displayRows, id: \.title) { row in
                stateRow(row.title, row.value)
            }
        }
    }
}

extension GuidanceConfiguration {
    var displayRows: [(title: String, value: String)] {
        func metres(_ value: Double) -> String { "\(value.formatted()) m" }
        func seconds(_ value: TimeInterval) -> String { "\(value.formatted()) s" }
        func degrees(_ value: Double) -> String { "\(value.formatted())°" }
        func speed(_ value: Double) -> String { "\((value * 3.6).formatted(.number.precision(.fractionLength(0...1)))) km/h" }
        return [
            ("Max accuracy", metres(maximumHorizontalAccuracy)),
            ("Off route", "\(metres(offRouteBaseDistance)) + accuracy"),
            ("Off route samples", "\(offRouteSampleCount)"),
            ("Stationary below", speed(stationarySpeed)),
            ("Snap backtrack", metres(snapBacktrackDistance)),
            ("Snap lookahead", metres(snapLookaheadMinimum)),
            ("Max plausible speed", speed(maximumPlausibleSpeed)),
            ("Heading mismatch", "\(degrees(headingMismatchAngle)), \(metres(headingMismatchPenalty))"),
            ("Bearing sample", metres(bearingSampleDistance)),
            ("Continue below", degrees(continueMaximumAngle)),
            ("Slight below", degrees(slightMaximumAngle)),
            ("Turn below", degrees(turnMaximumAngle)),
            ("Sharp below", degrees(sharpMaximumAngle)),
            ("Then window", metres(followingManeuverWindow)),
            ("Announce at", announcementDistances.map { metres($0) }.joined(separator: ", ")),
            ("Maneuver now", metres(maneuverNowDistance)),
            ("Passed after", metres(passedManeuverMargin)),
            ("Reference speed", speed(referenceSpeed)),
            ("Speed scale", "\(minimumSpeedScale.formatted())x to \(maximumSpeedScale.formatted())x"),
            ("Arrival", metres(arrivalDistance)),
            ("Same maneuver within", metres(duplicateManeuverRadius)),
            ("Reroute interval", seconds(minimumRerouteInterval)),
            ("Backoff cap", seconds(rerouteBackoffCap)),
            ("Throttled backoff", seconds(throttledBackoffMinimum)),
            ("Failed after", "\(rerouteFailuresBeforeFailed) failures"),
        ]
    }
}

#Preview {
    NavigationStack {
        NavigationSimulatorView()
    }
    .environment(NavigationSession())
    .preferredColorScheme(.dark)
}
