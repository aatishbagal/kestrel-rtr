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

// The owner's notes for every connection of this app run: once for its opening sequence and for each step
// sent by hand. They stay editable after the disconnect, so they can be filled in after the ride, and are
// exported with the capture.
struct WriteTrialResults: View {
    let bike: BLEBikeService

    @State private var selectedSession: Int?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static func hasNotes(_ session: BikeWriteTrialSession) -> Bool {
        hasSequenceNotes(session) || !session.manualStepsSent.isEmpty || session.riderNameObservation != nil || !session.phoneStatusTests.isEmpty
    }

    private static func hasSequenceNotes(_ session: BikeWriteTrialSession) -> Bool {
        session.openingSequence != nil && session.writes.contains { $0.origin == .openingSequence && $0.accepted }
    }

    private var sessions: [BikeWriteTrialSession] {
        bike.trialSessions.filter(Self.hasNotes).reversed()
    }

    private var session: BikeWriteTrialSession? {
        sessions.first { $0.id == selectedSession } ?? sessions.first
    }

    var body: some View {
        SettingsGroup("Write trial results") {
            Text("Tick what the cluster showed. Notes for every connection since Kestrel started stay editable and go into the export as owner notes.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.vertical, 6)
            if sessions.count > 1 {
                picker("Connection", selection: sessionBinding, options: sessions.map(\.id), stacksAtAccessibilitySizes: true) { id in
                    sessions.first { $0.id == id }.map(Self.sessionTitle) ?? ""
                }
            }
            if let session {
                notes(for: session)
            }
        }
    }

    private var sessionBinding: Binding<Int> {
        Binding {
            session?.id ?? 0
        } set: { newValue in
            selectedSession = newValue
        }
    }

    static func sessionTitle(_ session: BikeWriteTrialSession) -> String {
        let time = session.startedAt.formatted(date: .omitted, time: .shortened)
        return session.isOpen ? "\(session.id), connected" : "\(session.id) at \(time)"
    }

    @ViewBuilder
    private func notes(for session: BikeWriteTrialSession) -> some View {
        if let run = session.openingSequence, Self.hasSequenceNotes(session) {
            sequenceNotes(run.observation, in: session)
        }
        ForEach(session.manualStepsSent.sorted()) { step in
            Text("After \(step.code)")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.top, 6)
            answerRow("Bluetooth icon on cluster", step: step, session: session, answer: \.bluetoothIcon)
            answerRow("Telemetry started", step: step, session: session, answer: \.telemetryStarted)
            answerRow("Connection message on cluster", step: step, session: session, answer: \.connectionMessage)
            answerRow("Greeting on cluster", step: step, session: session, answer: \.greeting)
            answerRow("Battery indicator on cluster", step: step, session: session, answer: \.batteryIndicator)
            picker("Bluetooth icon seen after", selection: stepBinding(\.bluetoothIconMoment, step: step, in: session), options: BluetoothIconMoment.allCases) { $0.title }
        }
        if let observation = session.riderNameObservation {
            riderNameNotes(observation, in: session)
        }
        ForEach(session.phoneStatusTests) { test in
            phoneStatusTestNotes(test, in: session)
        }
    }

    // After one tap of the Developer screen's phone status test.
    @ViewBuilder
    private func phoneStatusTestNotes(_ test: PhoneStatusTestSend, in session: BikeWriteTrialSession) -> some View {
        Text("After phone status test \(test.id): \(test.hex)\(test.accepted ? "" : ", not sent")")
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.top, 6)
        phoneStatusRows(Binding {
            test.observation
        } set: { newValue in
            bike.setPhoneStatusTestObservation(newValue, test: test.id, inSession: session.id)
        })
    }

    @ViewBuilder
    private func phoneStatusRows(_ observation: Binding<PhoneStatusObservation>) -> some View {
        picker("Dash shows signal bars", selection: observation.signalBars, options: ClusterSignalBarsSighting.allCases) { $0.title }
        picker("Dash shows network type", selection: observation.networkType, options: ClusterNetworkTypeSighting.allCases) { $0.title }
        picker("Bluetooth icon seen after", selection: observation.bluetoothIconSeenAfter, options: BluetoothIconMoment.allCases) { $0.title }
    }

    private func stepBinding<Value>(_ path: WritableKeyPath<BikeTrialObservation, Value>, step: BikeWriteStep, in session: BikeWriteTrialSession) -> Binding<Value> {
        Binding {
            (session.observations[step] ?? BikeTrialObservation())[keyPath: path]
        } set: { newValue in
            var observation = session.observations[step] ?? BikeTrialObservation()
            observation[keyPath: path] = newValue
            bike.setObservation(observation, for: step, inSession: session.id)
        }
    }

    // After a rider name was sent from Settings and the ignition cycled. The name itself is never stored.
    @ViewBuilder
    private func riderNameNotes(_ observation: RiderNameObservation, in session: BikeWriteTrialSession) -> some View {
        Text("After the rider name was sent")
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.top, 6)
        picker("Greeting after M", selection: riderNameBinding(\.greetingAfterM, in: session), options: RiderNameGreeting.allCases) { $0.title }
        picker("Greeting matches the typed name", selection: riderNameBinding(\.greetingMatchesName, in: session), options: BikeTrialAnswer.allCases, stacksAtAccessibilitySizes: true) { $0.title }
    }

    private func riderNameBinding<Value>(_ path: WritableKeyPath<RiderNameObservation, Value>, in session: BikeWriteTrialSession) -> Binding<Value> {
        Binding {
            (session.riderNameObservation ?? RiderNameObservation())[keyPath: path]
        } set: { newValue in
            var observation = session.riderNameObservation ?? RiderNameObservation()
            observation[keyPath: path] = newValue
            bike.setRiderNameObservation(observation, inSession: session.id)
        }
    }

    @ViewBuilder
    private func sequenceNotes(_ observation: OpeningSequenceObservation, in session: BikeWriteTrialSession) -> some View {
        Text("During the opening sequence")
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.top, 6)
        sightingRows("Connection message on cluster", observation: observation, sighting: \.connectionMessage, in: session)
        sightingRows("Greeting on cluster", observation: observation, sighting: \.greeting, in: session)
        if observation.greeting.answer == .yes {
            picker("Greeting shows", selection: sequenceBinding(\.greetingContent, in: session), options: OpeningSequenceGreetingContent.allCases) { $0.title }
            picker("Greeting appeared without M", selection: sequenceBinding(\.greetingWithoutM, in: session), options: BikeTrialAnswer.allCases) { $0.title }
        }
        sightingRows("Bluetooth icon on cluster", observation: observation, sighting: \.bluetoothIcon, in: session)
        sightingRows("Battery indicator on cluster", observation: observation, sighting: \.batteryIndicator, in: session)
        if let values = session.openingSequence?.phoneStatus {
            Text("X sent: \(Packet.hex(values.status.bytes))")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.top, 6)
        }
        phoneStatusRows(sequenceBinding(\.phoneStatusNotes, in: session))
    }

    @ViewBuilder
    private func sightingRows(_ title: String, observation: OpeningSequenceObservation, sighting: WritableKeyPath<OpeningSequenceObservation, OpeningSequenceSighting>, in session: BikeWriteTrialSession) -> some View {
        picker(title, selection: sequenceBinding(sighting.appending(path: \.answer), in: session), options: BikeTrialAnswer.allCases) { $0.title }
        if observation[keyPath: sighting].answer == .yes {
            picker("When", selection: sequenceBinding(sighting.appending(path: \.timing), in: session), options: OpeningSequenceTiming.allCases) { $0.title }
        }
    }

    private func sequenceBinding<Value>(_ path: WritableKeyPath<OpeningSequenceObservation, Value>, in session: BikeWriteTrialSession) -> Binding<Value> {
        Binding {
            (session.openingSequence?.observation ?? OpeningSequenceObservation())[keyPath: path]
        } set: { newValue in
            var observation = session.openingSequence?.observation ?? OpeningSequenceObservation()
            observation[keyPath: path] = newValue
            bike.setOpeningSequenceObservation(observation, inSession: session.id)
        }
    }

    private func picker<Value: Hashable>(_ title: String, selection: Binding<Value>, options: [Value], stacksAtAccessibilitySizes: Bool = false, label: @escaping (Value) -> String) -> some View {
        let stacks = stacksAtAccessibilitySizes && dynamicTypeSize.isAccessibilitySize
        let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        return layout {
            Text(title)
                .accessibilityHidden(true)
            if !stacks {
                Spacer(minLength: 8)
            }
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

    private func answerRow(_ title: String, step: BikeWriteStep, session: BikeWriteTrialSession, answer: WritableKeyPath<BikeTrialObservation, BikeTrialAnswer>) -> some View {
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

// Unknown when the owner has not answered, so the pickers always have a value.
extension OpeningSequenceObservation {
    var phoneStatusNotes: PhoneStatusObservation {
        get { phoneStatus ?? PhoneStatusObservation() }
        set { phoneStatus = newValue }
    }
}

extension BikeTrialObservation {
    var bluetoothIconMoment: BluetoothIconMoment {
        get { bluetoothIconSeenAfter ?? .unknown }
        set { bluetoothIconSeenAfter = newValue }
    }
}
