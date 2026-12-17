import BikeKit
import BikeProtocol
import SwiftUI

// The phone status field test (prompt 3.8): one X record to 5502 per tap, while the bike is connected and
// live, at least 1.5 s apart. Nothing is repeated, queued or retried. With demo data the mock only logs it.
struct PhoneStatusTestBlock: View {
    let bikeService: KestrelBikeService

    @State private var signal = PhoneStatus.standard.signal
    @State private var battery = PhoneStatus.standard.battery
    @State private var networkClass = PhoneStatus.standard.networkClass
    @State private var isSending = false
    @State private var waitUntil: Date?
    @State private var result: String?
    @State private var networkNote: String?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    var body: some View {
        SettingsGroup("Phone status test") {
            note("Writes one X record to 5502, without response, per tap, at least 1.5 s apart. Nothing is repeated or retried. Missed calls and unread messages are always 00.")
            segmentedRow("Signal", selection: $signal, options: Array(PhoneStatus.signalRange)) { "\($0)" }
            segmentedRow("Battery", selection: $battery, options: Array(PhoneStatus.batteryRange)) { "\($0)" }
            segmentedRow("Network class", selection: $networkClass, options: PhoneNetworkClass.allCases) { $0.label }
            SettingsRow("Bytes") {
                Text(status.map { Packet.hex($0.bytes) } ?? "")
                    .font(.kestrelMeta.monospaced())
                    .textSelection(.enabled)
            }
            ActionRow("Use current phone network") {
                let read = bikeService.currentPhoneNetworkClass()
                networkClass = read
                networkNote = "Filled from the phone's network: \(read.label), class \(read.rawValue), with the 5G setting from Settings. Nothing was sent."
            }
            if let networkNote {
                note(networkNote)
            }
            ActionRow("Send phone status", action: send)
                .disabled(!canSend)
            if let reason = unavailableReason {
                note(reason)
            }
            if let result {
                note(result, isEmphasised: true)
            }
        }
        .onChange(of: status) {
            result = nil
        }
        .task(id: waitUntil) {
            guard let waitUntil else { return }
            try? await Task.sleep(for: .seconds(max(waitUntil.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            self.waitUntil = nil
        }
    }

    private var status: PhoneStatus? {
        PhoneStatus(signal: signal, battery: battery, networkClass: networkClass)
    }

    // Reads the published status so the row follows connection and live changes.
    private var refusal: BikeWriteError? {
        _ = bikeService.status
        return bikeService.phoneStatusTestRefusal
    }

    private var canSend: Bool {
        status != nil && !isSending && waitUntil == nil && refusal == nil
    }

    private var unavailableReason: String? {
        switch refusal {
        case .realSourceNotActive, .notConnected, .notLive, .notifyNotConfirmed:
            "Available while the bike is connected and its data is coming in."
        case .busy:
            "Unavailable while the opening sequence or a write-trial step is being sent."
        default:
            nil
        }
    }

    // Exactly one send per tap. The button stays off while sending and for 1.5 s afterwards.
    private func send() {
        guard !isSending, let status else { return }
        isSending = true
        let now = Date.now
        do {
            try bikeService.sendPhoneStatusTest(status)
            result = Self.sentText(status, source: bikeService.source)
        } catch {
            result = "\(Packet.hex(status.bytes)) not sent. \(error.message)"
        }
        waitUntil = now.addingTimeInterval(PhoneStatusTest.minimumSpacing.timeInterval)
        isSending = false
    }

    static func sentText(_ status: PhoneStatus, source: BikeSource) -> String {
        let hex = Packet.hex(status.bytes)
        return switch source {
        case .real: "Sent \(hex) (\(status.summary)). Accepted by CoreBluetooth; a write without response has no acknowledgement."
        case .mock: "Sent \(hex) (\(status.summary)) to the mock bike only. Nothing reached a real bike."
        }
    }

    private func segmentedRow<Value: Hashable>(_ title: String, selection: Binding<Value>, options: [Value], label: @escaping (Value) -> String) -> some View {
        HStack {
            Text(title)
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
        .settingsRowHeight()
        .sensoryFeedback(trigger: selection.wrappedValue) { _, _ in
            isHapticsEnabled ? .selection : nil
        }
    }

    private func note(_ text: String, isEmphasised: Bool = false) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(isEmphasised ? Color.bone : Color.boneSecondary)
            .padding(.vertical, 6)
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}

#Preview {
    let bikeService = KestrelBikeService.make(source: .mock)
    ScrollView {
        PhoneStatusTestBlock(bikeService: bikeService)
            .padding()
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
    .task {
        bikeService.start()
    }
}
