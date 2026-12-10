import BikeKit
import NavKit
import SwiftUI

struct DeveloperView: View {
    enum Section: String, CaseIterable, Identifiable {
        case log, send, tests

        var id: Self { self }

        var title: String {
            switch self {
            case .log: "Log"
            case .send: "Send"
            case .tests: "Tests"
            }
        }
    }

    let capture: PacketCapture

    @State private var section = Section.log
    @State private var isConfirmingClear = false
    @State private var redactsIdentifiers = true
    @State private var isSimulatorPresented = false
    @State private var isLiveActivityPresented = false
    @State private var isWatchLinkPresented = false
    @State private var isOnScreen = false
    @State private var screenAwake = ScreenAwakeHold()

    @Environment(LiveActivityController.self) private var liveActivity: LiveActivityController?
    @Environment(WatchSyncService.self) private var watchSync: WatchSyncService?
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true
    @AppStorage(SettingsKeys.bikeSource) private var source = BikeSource.mock
    @Environment(KestrelBikeService.self) private var bikeService: KestrelBikeService?
    @Environment(BikeConnectionManager.self) private var connectionManager: BikeConnectionManager?

    var body: some View {
        List {
            Text("Developer tools")
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
                .kestrelListRow()
            bikeBox
                .kestrelListRow()
            if let bikeService {
                RealBikeSection(bike: bikeService.real)
                PhoneStatusTestBlock(bikeService: bikeService)
                    .kestrelListRow()
            }
            simulatorRow
                .kestrelListRow()
            if liveActivity != nil {
                liveActivityRow
                    .kestrelListRow()
            }
            if watchSync != nil {
                watchLinkRow
                    .kestrelListRow()
            }
            Picker("Section", selection: $section) {
                ForEach(Section.allCases) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(trigger: section) { _, _ in
                isHapticsEnabled ? .selection : nil
            }
            .kestrelListRow(top: 12)

            switch section {
            case .log:
                PacketLogView(capture: capture)
            case .send:
                mockOnlyNote
                ManualPacketSenderView(capture: capture)
                    .disabled(source == .real)
            case .tests:
                mockOnlyNote
                ClusterTestsView(capture: capture)
                    .disabled(source == .real)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: export, preview: SharePreview("Packet capture")) {
                    Label("Export capture", systemImage: "square.and.arrow.up")
                }
                .disabled(capture.allEntries.isEmpty && (bikeService?.real.trialSessions.isEmpty ?? true))
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Toggle("Redact identifiers in export", isOn: $redactsIdentifiers)
                    Button(role: .destructive) {
                        isConfirmingClear = true
                    } label: {
                        Label("Clear log", systemImage: "trash")
                    }
                    .disabled(capture.entries.isEmpty)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
        .confirmationDialog("Clear the packet log?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
            Button("Clear log", role: .destructive, action: capture.clear)
        } message: {
            Text("Export the capture first to keep it.")
        }
        .navigationDestination(isPresented: $isSimulatorPresented) {
            NavigationSimulatorView()
        }
        .navigationDestination(isPresented: $isLiveActivityPresented) {
            if let liveActivity {
                LiveActivityTestView(controller: liveActivity)
            }
        }
        .navigationDestination(isPresented: $isWatchLinkPresented) {
            if let watchSync {
                WatchLinkTestView(sync: watchSync)
            }
        }
        .onAppear {
            capture.start()
            isOnScreen = true
            bikeService?.real.logLifecycle("Developer screen appeared")
        }
        .onDisappear {
            isOnScreen = false
            screenAwake.update(holding: false)
            bikeService?.real.logLifecycle("Developer screen disappeared")
        }
        .onChange(of: keepsScreenAwake, initial: true) { _, hold in
            screenAwake.update(holding: hold)
        }
    }

    private var keepsScreenAwake: Bool {
        guard let bikeService else { return false }
        return ScreenAwakeHold.shouldHold(isOnScreen: isOnScreen, scenePhase: scenePhase, source: source, phase: bikeService.real.phase)
    }

    private var export: CaptureExport {
        CaptureExport(
            entries: capture.allEntries,
            redactsIdentifiers: redactsIdentifiers,
            source: source,
            trialSessions: bikeService?.real.trialSessions ?? [],
            connectionHistory: connectionManager?.history ?? [],
            connectionTimings: connectionManager?.timings ?? []
        )
    }

    @ViewBuilder
    private var mockOnlyNote: some View {
        if source == .real {
            Text("Mock only. The real bike is selected, so these tools are off until you switch the source back to Mock. They never write to the bike.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .kestrelListRow(top: 12)
        }
    }

    private var simulatorRow: some View {
        screenRow("Navigation simulator") {
            isSimulatorPresented = true
        }
    }

    private var liveActivityRow: some View {
        screenRow("Live Activity") {
            isLiveActivityPresented = true
        }
    }

    private var watchLinkRow: some View {
        screenRow("Watch link") {
            isWatchLinkPresented = true
        }
    }

    // A NavigationLink row would get the List's own disclosure chevron on top of the box's chevron.
    private func screenRow(_ title: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            SettingsRow(title) {
                Image(systemName: "chevron.right")
                    .font(.kestrelMeta.weight(.semibold))
                    .foregroundStyle(Color.boneTertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(.kestrelLabel)
        .kestrelBox()
    }

    private var bikeBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(source == .mock ? "Mock bike" : "Real bike") {
                Text(bikeText)
                    .monospacedDigit()
                    .foregroundStyle(capture.bikeStatus.connection == .connected ? Color.bone : Color.boneSecondary)
            }
            Text(source == .mock
                ? "Synthetic. Received entries are N112 records built by the mock and cut into notification-sized chunks, sent packets only reach this log, and every byte layout is an unverified guess."
                : "Real. Received entries are what the bike sent on 5501 and the read-only reads, exactly as received. Sent entries are the opening sequence's and the write trial's records to 5502.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.bottom, 8)
            if capture.isOverridingBike, source == .mock {
                ActionRow("Resume simulation", action: capture.resumeSimulation)
            }
        }
        .font(.kestrelLabel)
        .kestrelBox()
    }

    private var bikeText: String {
        let connection = PacketCapture.describe(capture.bikeStatus.connection)
        let overridden = capture.isOverridingBike ? " · Overridden" : ""
        guard let telemetry = capture.bikeStatus.telemetry else { return connection + overridden }
        return "\(telemetry.speedKmh) km/h\(overridden)"
    }
}

#Preview {
    let bikeService = MockBikeService()
    NavigationStack {
        DeveloperView(capture: PacketCapture(bikeService: bikeService))
    }
    .environment(NavigationSession())
    .preferredColorScheme(.dark)
    .task {
        bikeService.start()
    }
}
