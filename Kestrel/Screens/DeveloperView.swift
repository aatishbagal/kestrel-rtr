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
    @State private var isSimulatorPresented = false
    @State private var isLiveActivityPresented = false

    @Environment(LiveActivityController.self) private var liveActivity: LiveActivityController?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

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
            simulatorRow
                .kestrelListRow()
            if liveActivity != nil {
                liveActivityRow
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
                ManualPacketSenderView(capture: capture)
            case .tests:
                ClusterTestsView(capture: capture)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: CaptureExport(entries: capture.entries), preview: SharePreview("Packet capture")) {
                    Label("Export capture", systemImage: "square.and.arrow.up")
                }
                .disabled(capture.entries.isEmpty)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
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
        .onAppear(perform: capture.start)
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
            SettingsRow("Mock bike") {
                Text(bikeText)
                    .monospacedDigit()
                    .foregroundStyle(capture.bikeStatus.connection == .connected ? Color.bone : Color.boneSecondary)
            }
            Text("Synthetic. There is no Bluetooth link until milestone 4: received packets are built from the mock bike, sent packets only reach this log, and every byte layout is an unverified guess.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.bottom, 8)
            if capture.isOverridingBike {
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
