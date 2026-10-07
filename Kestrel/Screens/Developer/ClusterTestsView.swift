import BikeKit
import SwiftUI

// Rows for the Developer screen's list. The tests run in PacketCapture, so they keep going while the
// developer switches to the log.
struct ClusterTestsView: View {
    static let holdOptions: [Duration] = [.milliseconds(250), .seconds(1), .seconds(3), .seconds(5)]

    let capture: PacketCapture

    @State private var hold = Duration.seconds(3)

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    var body: some View {
        Text("Local only. Each test builds the packets for the cluster display investigation in the project plan and logs them; nothing reaches a cluster until Bluetooth arrives, so results can't be checked until the hands-on work in milestone 3.")
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .kestrelListRow(top: 12)

        if let run = capture.testRun {
            progressBox(run)
                .kestrelListRow()
        }

        SettingsGroup("Hold each step") {
            Picker("Hold each step", selection: $hold) {
                ForEach(Self.holdOptions, id: \.self) { option in
                    Text(Self.holdTitle(option)).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .disabled(capture.isTestRunning)
            .settingsRowHeight()
            .sensoryFeedback(trigger: hold) { _, _ in
                isHapticsEnabled ? .selection : nil
            }
        }
        .kestrelListRow()

        ForEach(ClusterTest.allCases) { test in
            Button {
                capture.run(test, hold: hold)
            } label: {
                testRow(test)
            }
            .buttonStyle(.plain)
            .disabled(capture.isTestRunning)
            .kestrelListRow()
        }
    }

    private func progressBox(_ run: PacketCapture.TestRun) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(run.test.title)
                    .font(.kestrelLabelEmphasized)
                Spacer(minLength: 8)
                Text(run.isFinished ? "Finished" : "Step \(run.index + 1) of \(run.stepCount)")
                    .font(.kestrelSecondaryLabel)
                    .monospacedDigit()
                    .foregroundStyle(Color.boneSecondary)
            }
            Text(run.step.value)
                .font(.kestrelBoxNumber(size: 44))
                .contentTransition(.numericText())
            Text(run.step.detail)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .lineLimit(1)
            ProgressView(value: Double(run.isFinished ? run.stepCount : run.index + 1), total: Double(run.stepCount))
                .accessibilityLabel("Progress")
            if run.isFinished {
                Text("\(run.stepCount) steps logged.")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            } else {
                Button("Stop test", action: capture.stopTest)
                    .buttonStyle(.kestrelLight)
            }
        }
        .kestrelBox()
        .accessibilityElement(children: .contain)
    }

    private func testRow(_ test: ClusterTest) -> some View {
        let steps = test.steps().count
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(test.title)
                    .font(.kestrelLabel)
                Text(test.summary)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                Text("\(steps) steps, about \(Self.durationText(hold * steps))")
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill")
                .font(.kestrelMeta.weight(.semibold))
                .foregroundStyle(Color.boneTertiary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(capture.isTestRunning ? Color.boneTertiary : Color.bone)
        .kestrelBox(cornerRadius: KestrelRadius.listRow)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Runs the test and logs every packet")
    }

    private static func holdTitle(_ duration: Duration) -> String {
        duration.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow))
    }

    private static func durationText(_ duration: Duration) -> String {
        duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }
}

#Preview {
    let bikeService = MockBikeService()
    List {
        ClusterTestsView(capture: PacketCapture(bikeService: bikeService))
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
