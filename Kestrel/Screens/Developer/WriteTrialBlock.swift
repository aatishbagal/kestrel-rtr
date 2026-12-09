import BikeKit
import BikeProtocol
import SwiftUI

// The guarded write trial: one button per step in a fixed order, each behind a confirmation that shows
// the exact bytes. Shown only while the real bike is connected with notify on 5501 confirmed.
struct WriteTrialBlock: View {
    let bike: BLEBikeService

    @State private var networkClass = BikeTrialNetworkClass.zero
    @State private var pendingPlan: BikeWritePlan?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    var body: some View {
        SettingsGroup("Write trial") {
            note("Each step writes the bytes shown in its confirmation to 5502, without response, then listens for 10 seconds. Steps go in order, once each per connection. Nothing is retried.")
            HStack {
                Text("Network class")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Network class", selection: $networkClass) {
                    ForEach(BikeTrialNetworkClass.allCases) { value in
                        Text("\(value.rawValue)").tag(value)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            .settingsRowHeight()
            .sensoryFeedback(trigger: networkClass) { _, _ in
                isHapticsEnabled ? .selection : nil
            }
            if let session = bike.openSession, !session.networkClassesSent.isEmpty {
                SettingsRow("Network class sent") {
                    Text(session.networkClassesSent.map { "\($0.rawValue)" }.joined(separator: ", "))
                        .monospacedDigit()
                }
            }
            if let step = bike.sendingStep {
                SettingsRow("Sending \(step.code)")
            }
            if let window = bike.activeWindow {
                SettingsRow("Listening after \(window.step.code)") {
                    Text(timerInterval: window.startedAt...window.endsAt, countsDown: true)
                        .monospacedDigit()
                }
            }
            if let reason = bike.openSession?.haltReason {
                note(reason)
            }
            if bike.isOpeningSequenceActive {
                note("The steps are unavailable while the opening sequence runs.")
            }
            ForEach(BikeWriteStep.allCases) { step in
                stepRow(step)
            }
            ActionRow("Stop", action: bike.stopWriteTrial)
        }
        .confirmationDialog(
            pendingPlan.map { "\($0.step.title) to the bike?" } ?? "",
            isPresented: Binding(get: { pendingPlan != nil }, set: { if !$0 { pendingPlan = nil } }),
            titleVisibility: .visible,
            presenting: pendingPlan
        ) { plan in
            Button("Send to 5502") {
                bike.send(plan)
            }
            Button("Cancel", role: .cancel) {}
        } message: { plan in
            Text(Self.confirmationMessage(for: plan))
        }
    }

    private func stepRow(_ step: BikeWriteStep) -> some View {
        let isAvailable = bike.canSend(step, networkClass: networkClass)
        return Button {
            pendingPlan = bike.plan(step, networkClass: networkClass)
        } label: {
            SettingsRow(step.title) {
                Text(bike.openSession?.stepsSent.contains(step) == true ? "Sent" : "")
            }
            .foregroundStyle(isAvailable ? Color.bone : Color.boneTertiary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.vertical, 6)
    }

    static func confirmationMessage(for plan: BikeWritePlan) -> String {
        let target = "Characteristic \(BikeWritePolicy.characteristic.characteristic), write without response."
        let hex = Set(plan.records.map(\.bytes)).map { Packet.hex($0) }.joined(separator: "\n")
        let repeats = plan.records.count > 1 ? "\nSent \(plan.records.count) times, 200 ms apart." : ""
        return "\(target)\n\n\(hex)\(repeats)"
    }
}

// The owner's notes for each step sent by hand in the latest session, and once for its opening sequence,
// kept after a disconnect so they can be ticked once the bike is parked, and exported with the capture.
struct WriteTrialResults: View {
    let bike: BLEBikeService
    let session: BikeWriteTrialSession

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    var body: some View {
        SettingsGroup("Write trial results") {
            Text("Tick what the cluster showed after each step. These go into the export as owner notes.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.vertical, 6)
            if let run = session.openingSequence, session.writes.contains(where: { $0.origin == .openingSequence && $0.accepted }) {
                sequenceNotes(run.observation)
            }
            ForEach(session.manualStepsSent.sorted()) { step in
                Text("After \(step.code)")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .padding(.top, 6)
                answerRow("Bluetooth icon on cluster", step: step, answer: \.bluetoothIcon)
                answerRow("Telemetry started", step: step, answer: \.telemetryStarted)
                answerRow("Connection message on cluster", step: step, answer: \.connectionMessage)
                answerRow("Greeting on cluster", step: step, answer: \.greeting)
                answerRow("Battery indicator on cluster", step: step, answer: \.batteryIndicator)
            }
        }
    }

    @ViewBuilder
    private func sequenceNotes(_ observation: OpeningSequenceObservation) -> some View {
        Text("During the opening sequence")
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.top, 6)
        sightingRows("Connection message on cluster", observation: observation, sighting: \.connectionMessage)
        sightingRows("Greeting on cluster", observation: observation, sighting: \.greeting)
        if observation.greeting.answer == .yes {
            picker("Greeting appeared without M", selection: sequenceBinding(\.greetingWithoutM), options: BikeTrialAnswer.allCases) { $0.title }
        }
        sightingRows("Bluetooth icon on cluster", observation: observation, sighting: \.bluetoothIcon)
        sightingRows("Battery indicator on cluster", observation: observation, sighting: \.batteryIndicator)
    }

    @ViewBuilder
    private func sightingRows(_ title: String, observation: OpeningSequenceObservation, sighting: WritableKeyPath<OpeningSequenceObservation, OpeningSequenceSighting>) -> some View {
        picker(title, selection: sequenceBinding(sighting.appending(path: \.answer)), options: BikeTrialAnswer.allCases) { $0.title }
        if observation[keyPath: sighting].answer == .yes {
            picker("When", selection: sequenceBinding(sighting.appending(path: \.timing)), options: OpeningSequenceTiming.allCases) { $0.title }
        }
    }

    private func sequenceBinding<Value>(_ path: WritableKeyPath<OpeningSequenceObservation, Value>) -> Binding<Value> {
        Binding {
            (session.openingSequence?.observation ?? OpeningSequenceObservation())[keyPath: path]
        } set: { newValue in
            var observation = session.openingSequence?.observation ?? OpeningSequenceObservation()
            observation[keyPath: path] = newValue
            bike.setOpeningSequenceObservation(observation, inSession: session.id)
        }
    }

    private func picker<Value: Hashable>(_ title: String, selection: Binding<Value>, options: [Value], label: @escaping (Value) -> String) -> some View {
        HStack {
            Text(title)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }
        }
        .settingsRowHeight()
        .sensoryFeedback(trigger: selection.wrappedValue) { _, _ in
            isHapticsEnabled ? .selection : nil
        }
    }

    private func answerRow(_ title: String, step: BikeWriteStep, answer: WritableKeyPath<BikeTrialObservation, BikeTrialAnswer>) -> some View {
        let selection = Binding {
            session.observations[step]?[keyPath: answer] ?? .unknown
        } set: { newValue in
            var observation = session.observations[step] ?? BikeTrialObservation()
            observation[keyPath: answer] = newValue
            bike.setObservation(observation, for: step, inSession: session.id)
        }
        return HStack {
            Text(title)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            Picker(title, selection: selection) {
                ForEach(BikeTrialAnswer.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
        }
        .settingsRowHeight()
        .sensoryFeedback(trigger: selection.wrappedValue) { _, _ in
            isHapticsEnabled ? .selection : nil
        }
    }
}
