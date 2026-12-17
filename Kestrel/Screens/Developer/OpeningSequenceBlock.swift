import BikeKit
import BikeProtocol
import SwiftUI

// The automatic opening sequence: V, X three times, START and H, once per connection, behind a toggle.
// The button sends the same records once, behind a confirmation that shows every byte.
struct OpeningSequenceBlock: View {
    let bike: BLEBikeService

    @AppStorage(SettingsKeys.runsOpeningSequence) private var runsAfterConnecting = false
    @AppStorage(SettingsKeys.openingSequenceGap) private var storedGap = OpeningSequence.defaultGapMilliseconds
    @State private var pendingPlan: OpeningSequencePlan?

    var body: some View {
        SettingsGroup("Opening sequence") {
            OpeningSequenceNote(text: "Sends V, X three times, START and H to 5502, without response, once per connection, starting 500 ms after notify on 5501 is confirmed. Nothing is retried. The toggle applies from the next connection.")
            SettingsToggle("Run the opening sequence after connecting", isOn: $runsAfterConnecting)
            Stepper(value: gap, in: OpeningSequence.gapRange, step: OpeningSequence.gapStep) {
                SettingsRow("Gap between records") {
                    Text("\(gap.wrappedValue) ms")
                        .monospacedDigit()
                }
            }
            .settingsRowHeight()
            .disabled(bike.isOpeningSequenceActive)
            OpeningSequenceNote(text: Self.gapNote)
            OpeningSequenceStatus(progress: bike.openingSequenceProgress)
            OpeningSequenceNote(text: "M is not part of the sequence. The cluster stores the M text and greets with it, so the name is left as it is.")
            ActionRow("Run opening sequence") {
                pendingPlan = bike.openingSequencePlan()
            }
            .disabled(!bike.canRunOpeningSequence)
        }
        .confirmationDialog(
            "Run the opening sequence?",
            isPresented: Binding(get: { pendingPlan != nil }, set: { if !$0 { pendingPlan = nil } }),
            titleVisibility: .visible,
            presenting: pendingPlan
        ) { plan in
            Button("Send to 5502") {
                bike.runOpeningSequence(plan)
            }
            Button("Cancel", role: .cancel) {}
        } message: { plan in
            Text(Self.confirmationMessage(for: plan, repeatGapMilliseconds: bike.phoneStatusGapMilliseconds))
        }
    }

    static let gapNote = "500 ms is proven on this bike; shorter gaps are untested."

    // Never stores a gap outside 100 to 1000 ms.
    private var gap: Binding<Int> {
        Binding {
            OpeningSequence.clampedGap(milliseconds: storedGap)
        } set: { newValue in
            storedGap = OpeningSequence.clampedGap(milliseconds: newValue)
        }
    }

    static func confirmationMessage(for plan: OpeningSequencePlan, repeatGapMilliseconds: Int) -> String {
        let target = "Characteristic \(BikeWritePolicy.characteristic.characteristic), write without response."
        let lines = plan.steps.compactMap { step -> String? in
            guard let record = step.records.first else { return nil }
            let hex = Packet.hex(record.bytes)
            switch record {
            case .phoneStatus:
                return "\(step.step.code)  \(hex), \(step.records.count) times, \(repeatGapMilliseconds) ms apart"
            case .time(let clock):
                return "\(step.step.code)  \(hex), for \(String(format: "%02d:%02d", clock.hour, clock.minute))"
            default:
                return "\(step.step.code)  \(hex)"
            }
        }
        let phoneStatus = "X values: \(plan.phoneStatus.logText)."
        let timing = "\(plan.gapMilliseconds) ms between records. M is not sent."
        return "\(target)\n\n\(lines.joined(separator: "\n"))\n\n\(phoneStatus)\n\(timing)"
    }
}

struct OpeningSequenceStatus: View {
    let progress: OpeningSequenceProgress

    var body: some View {
        SettingsRow("Status") {
            Text(summary)
        }
        if case .stopped(let reason) = progress {
            OpeningSequenceNote(text: reason)
        }
    }

    private var summary: String {
        if case .stopped = progress {
            return "Stopped"
        }
        return progress.text
    }
}

// Time to the first record, the record rate and stalls after START. A stall is only a notice.
struct StreamHealthBlock: View {
    let session: BikeWriteTrialSession
    let health: BikeStreamHealth

    var body: some View {
        SettingsGroup("Stream health") {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let now = session.endedAt ?? context.date
                VStack(alignment: .leading, spacing: 0) {
                    SettingsRow("START to first record") {
                        Text(health.secondsToFirstRecord.map { "\(Int(($0 * 1000).rounded())) ms" } ?? "Waiting")
                            .monospacedDigit()
                    }
                    SettingsRow("Records per second, last 5 s") {
                        Text(health.recordsPerSecond(at: now), format: .number.precision(.fractionLength(1)))
                            .monospacedDigit()
                    }
                    SettingsRow("Stalls") {
                        Text("\(health.stalls.count)")
                            .monospacedDigit()
                    }
                    if session.isOpen, health.isSilentTooLong(at: now) {
                        OpeningSequenceNote(text: "No record for \(Int(health.silence(at: now))) s while connected. Nothing is resent and Kestrel does not reconnect.")
                    }
                }
            }
        }
    }
}

struct OpeningSequenceNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.vertical, 6)
    }
}

#Preview("Status in every state") {
    let states: [OpeningSequenceProgress] = [
        .notRun,
        .waiting,
        .sending(.deviceName, repeat: 1),
        .sending(.phoneStatus, repeat: 1),
        .sending(.phoneStatus, repeat: 2),
        .sending(.phoneStatus, repeat: 3),
        .sending(.start, repeat: 1),
        .sending(.time, repeat: 1),
        .finished,
        .stopped("Disconnected by the bike: CBError 6, timed out (the bike went silent or ignition was turned off)"),
        .stopped("X 1 of 3 not sent. CoreBluetooth is not ready to send a write without response. Nothing was sent or queued."),
    ]
    ScrollView {
        VStack(spacing: 0) {
            ForEach(Array(states.enumerated()), id: \.offset) { _, state in
                SettingsGroup(state.text) {
                    OpeningSequenceStatus(progress: state)
                }
            }
        }
        .padding()
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}

#Preview("Confirmation message") {
    let plan = OpeningSequencePlan(gapMilliseconds: OpeningSequence.defaultGapMilliseconds, at: .now)!
    ScrollView {
        SettingsGroup("Run the opening sequence?") {
            OpeningSequenceNote(text: OpeningSequenceBlock.confirmationMessage(for: plan, repeatGapMilliseconds: 200))
        }
        .padding()
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}
