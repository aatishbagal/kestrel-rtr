import BikeKit
import BikeProtocol
import SwiftUI

// The name the cluster greets the rider with. The typed name stays on this device; it reaches the bike only
// when the owner taps Send to bike and confirms the exact bytes: one M write to 5502, never retried, and
// never sent automatically. In demo mode the same screen works against the mock, which only logs.
struct ClusterGreetingSection: View {
    @AppStorage(SettingsKeys.riderName) private var typedName = ""
    @AppStorage(SettingsKeys.riderNameLastSentAt) private var lastSentStamp: Double = 0
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real

    @Environment(KestrelBikeService.self) private var bikeService: KestrelBikeService?
    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?
    @Environment(\.isDemoMode) private var isDemoMode

    @State private var pendingName: RiderName?
    @State private var isSending = false
    @State private var sentInThisVisit = false
    @State private var failure: String?
    @State private var waitUntil: Date?

    var body: some View {
        if isDemoMode {
            SettingsGroup("Cluster greeting") {
                DemoUnavailableRow(title: "Rider name", detail: "With your own bike, the cluster greets you with this name when it starts.")
            }
        } else {
            greeting
        }
    }

    private var greeting: some View {
        SettingsGroup("Cluster greeting") {
            nameField
            if let problem = Self.problem(typedName) {
                note(problem.message, isEmphasised: true)
            }
            note("Shown on the bike cluster when it starts. Saved on the cluster, not in Kestrel.")
            ActionRow("Send to bike") {
                if case .success(let name) = RiderName.validate(typedName) {
                    failure = nil
                    pendingName = name
                }
            }
            .disabled(!canSend)
            if let reason = unavailableReason {
                note(reason)
            }
            if let lastSent {
                SettingsRow("Sent") {
                    Text(Self.sentText(lastSent, now: .now))
                        .monospacedDigit()
                }
                if sentInThisVisit {
                    note("Switch the ignition off and on to see the greeting.")
                }
            }
            if let failure {
                note(failure, isEmphasised: true)
            }
        }
        .confirmationDialog(
            "Send this name to the bike?",
            isPresented: Binding(get: { pendingName != nil }, set: { if !$0 { pendingName = nil } }),
            titleVisibility: .visible,
            presenting: pendingName
        ) { name in
            Button("Send to bike") {
                send(name)
            }
            Button("Cancel", role: .cancel) {}
        } message: { name in
            Text(Self.confirmationMessage(for: name))
        }
        .task(id: waitUntil) {
            guard let waitUntil else { return }
            try? await Task.sleep(for: .seconds(max(waitUntil.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            self.waitUntil = nil
        }
    }

    private var nameField: some View {
        let count = RiderName.count(of: typedName)
        return HStack {
            TextField("Rider name", text: $typedName)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.done)
                .onChange(of: typedName) {
                    failure = nil
                }
            Spacer(minLength: 8)
            Text("\(count)/\(RiderName.maximumLength)")
                .font(.kestrelMeta)
                .monospacedDigit()
                .foregroundStyle(count > RiderName.maximumLength ? Color.bone : Color.boneSecondary)
                .accessibilityLabel("\(count) of \(RiderName.maximumLength) characters")
        }
        .settingsRowHeight()
    }

    private func note(_ text: String, isEmphasised: Bool = false) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(isEmphasised ? Color.bone : Color.boneSecondary)
            .padding(.vertical, 6)
    }

    // Live means records are arriving: the real bike's manager says live, or the demo bike is streaming.
    private var isLive: Bool {
        guard let bikeService else { return false }
        switch bikeService.source {
        case .real: return connection?.state == .live
        case .mock: return bikeService.status.connection == .connected && bikeService.status.telemetry != nil
        }
    }

    private var isNameValid: Bool {
        if case .success = RiderName.validate(typedName) { true } else { false }
    }

    private var canSend: Bool {
        isLive && isNameValid && !isSending && waitUntil == nil
    }

    private var unavailableReason: String? {
        guard isNameValid, !isLive else { return nil }
        return "Available while the bike is connected and its data is coming in."
    }

    private var lastSent: Date? {
        lastSentStamp > 0 ? Date(timeIntervalSince1970: lastSentStamp) : nil
    }

    // Exactly one send per confirmed tap. The button stays off while sending and for 10 s afterwards.
    private func send(_ name: RiderName) {
        guard !isSending, let bikeService else { return }
        isSending = true
        let now = Date.now
        do {
            try bikeService.sendRiderName(name)
            lastSentStamp = now.timeIntervalSince1970
            sentInThisVisit = true
            failure = nil
        } catch {
            failure = error.message
        }
        waitUntil = now.addingTimeInterval(Double(RiderNameSend.cooldown.components.seconds))
        isSending = false
    }

    static func problem(_ input: String) -> RiderName.Problem? {
        guard !input.isEmpty, case .failure(let problem) = RiderName.validate(input) else { return nil }
        return problem
    }

    static func confirmationMessage(for name: RiderName) -> String {
        """
        Text: \(name.text)
        Bytes: \(Packet.hex(N112Builders.riderName(name)))
        Characteristic \(BikeWritePolicy.characteristic.characteristic), write without response.

        This replaces the name stored on the cluster. Kestrel cannot read the old name back.
        """
    }

    static func sentText(_ date: Date, now: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .shortened)
    }
}
