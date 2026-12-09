import RideActivity
import SwiftUI

struct LiveActivityTestView: View {
    let controller: LiveActivityController

    @State private var tester: LiveActivityTester
    @State private var samples = RideActivitySamples.all()
    @State private var sampleID = RideActivitySamples.all().first?.id ?? ""
    @State private var isEnabled = false

    @Environment(\.scenePhase) private var scenePhase

    init(controller: LiveActivityController) {
        self.controller = controller
        _tester = State(initialValue: LiveActivityTester(host: controller.host))
    }

    private var sample: RideActivitySample? {
        samples.first { $0.id == sampleID }
    }

    var body: some View {
        List {
            Text("Live Activity")
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
                .kestrelListRow()
            Text("Starts a separate test activity in a fixed state so the lock screen and Dynamic Island can be checked without riding. Its End buttons only act on a real ride.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .kestrelListRow(top: 8)
            statusGroup
                .kestrelListRow()
            stateGroup
                .kestrelListRow()
            controls
                .kestrelListRow(top: 12)
            endGroup
                .kestrelListRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refresh()
            }
        }
    }

    private var statusGroup: some View {
        SettingsGroup("Status") {
            SettingsRow("Live Activities") {
                Text(isEnabled ? "On" : "Off")
            }
            SettingsRow("Ride activity") {
                Text(controller.activityID == nil ? "None" : "Running")
            }
            SettingsRow("Test activity") {
                Text(tester.activityID == nil ? "None" : "Running")
            }
            if let problem = tester.message ?? controller.problem ?? (isEnabled ? nil : LiveActivityController.disabledReason) {
                Text(problem)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .padding(.bottom, 8)
            }
        }
    }

    private var stateGroup: some View {
        SettingsGroup("State") {
            HStack {
                Text("State")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("State", selection: $sampleID) {
                    ForEach(samples) { sample in
                        Text(sample.title).tag(sample.id)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
        }
    }

    private var controls: some View {
        HStack(spacing: BentoGrid.spacing) {
            Button(tester.activityID == nil ? "Start" : "Restart") {
                samples = RideActivitySamples.all()
                if let sample {
                    tester.start(sample)
                }
            }
            .buttonStyle(.kestrelLight)
            Button("Update") {
                if let sample {
                    tester.update(sample)
                }
            }
            .buttonStyle(.kestrelDark)
            .disabled(tester.activityID == nil)
        }
    }

    private var endGroup: some View {
        SettingsGroup("End") {
            ActionRow("End with summary") {
                if let sample {
                    tester.endWithSummary(sample)
                }
            }
            .disabled(tester.activityID == nil)
            ActionRow("End now", action: tester.endNow)
                .disabled(tester.activityID == nil)
        }
    }

    private func refresh() {
        isEnabled = controller.areActivitiesEnabled
    }
}
