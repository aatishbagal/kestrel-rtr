import BikeKit
import SwiftUI

// One-time pairing: asks for Bluetooth only now, lists bikes whose names start with TVS, connects to the
// one the owner picks and sends the opening sequence once so the cluster reacts. The bike is remembered only
// once the sequence has gone out. On a new bond iOS shows its own pop-up for the number on the bike's
// display; Kestrel only says that pairing is waiting to be completed.
struct BikePairingSheet: View {
    let manager: BikeConnectionManager
    let tryWithoutBike: () -> Void

    @AppStorage(SettingsKeys.bikePaired) private var isBikePaired = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    private var bike: BLEBikeService { manager.service }

    var body: some View {
        NavigationStack {
            List {
                Text("Pair bike")
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .accessibilityAddTraits(.isHeader)
                    .kestrelListRow(top: 4)
                SettingsGroup("Before you start") {
                    note("Switch the bike's ignition on and keep this phone next to it.")
                    note("If two bikes are in range, pick one: its cluster shows the connection when Kestrel sends its opening sequence. If your cluster stays as it was, pair again and pick the other one.")
                }
                .kestrelListRow()
                progress
                    .kestrelListRow()
                if (manager.pairing == .searching && bike.radioState == .poweredOn) || isFailed {
                    foundBikes
                        .kestrelListRow()
                }
                if !isBikePaired, manager.pairing != .paired {
                    SettingsGroup("No bike here") {
                        note("Look around Kestrel with a simulated bike and sample data.")
                        ActionRow("Try without a bike", action: tryWithoutBike)
                    }
                    .kestrelListRow()
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.background)
            .toolbar {
                if manager.pairing == .paired {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            dismiss()
                        }
                    }
                }
            }
        }
        .task {
            manager.startPairing()
        }
        .sensoryFeedback(trigger: isFailed) { _, failed in
            isHapticsEnabled && failed ? .error : nil
        }
    }

    private var isFailed: Bool {
        if case .failed = manager.pairing { true } else { false }
    }

    @ViewBuilder
    private var progress: some View {
        SettingsGroup("Status") {
            SettingsRow("Bluetooth") {
                Text(BLEBikeService.describe(bike.radioState))
            }
            switch bike.radioState {
            case .unauthorized:
                note("Bluetooth is not allowed for Kestrel. Allow it in the Settings app, then come back.")
            case .poweredOff:
                note("Bluetooth is off. Turn it on in Control Center.")
            case .unsupported:
                note("This device has no Bluetooth Kestrel can use, such as the Simulator.")
            case .unknown, .resetting, .poweredOn:
                EmptyView()
            }
            SettingsRow("Pairing") {
                Text(pairingText)
                    .foregroundStyle(manager.pairing == .paired ? Color.bone : Color.boneSecondary)
            }
            if manager.showsPairingPrompt, manager.pairing?.isConnecting == true {
                note(BikeConnectionManager.pairingPromptText)
            }
            if case .failed(let reason) = manager.pairing {
                note(reason)
            }
            if manager.pairing == .paired {
                note("Kestrel remembers this bike on this phone only, and connects to it on its own when you switch the ignition on.")
            }
        }
    }

    private var foundBikes: some View {
        SettingsGroup("Bikes nearby") {
            if bike.isScanning, bike.advertisements.isEmpty {
                HStack {
                    Text("Looking for bikes")
                    Spacer(minLength: 8)
                    ProgressView()
                }
                .settingsRowHeight()
            } else if bike.advertisements.isEmpty {
                note("No bike found. Check that the ignition is on, then scan again.")
            }
            ForEach(bike.advertisements) { advertisement in
                Button {
                    manager.pair(with: advertisement)
                } label: {
                    SettingsRow(advertisement.maskedName) {
                        Text("\(advertisement.rssi) dBm")
                            .monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(advertisement.maskedName), signal \(advertisement.rssi) dBm")
                .accessibilityHint("Connects and sends the opening sequence so the cluster reacts")
            }
            if !bike.isScanning {
                ActionRow("Scan again") {
                    manager.scanForPairing()
                }
                .disabled(bike.radioState != .poweredOn)
            }
        }
    }

    private var pairingText: String {
        switch manager.pairing {
        case nil, .searching:
            bike.radioState != .poweredOn ? "Waiting for Bluetooth" : bike.isScanning ? "Scanning" : "Pick your bike"
        case .connecting: "Connecting"
        case .settingUp: "Setting up"
        case .sendingOpeningSequence: "Sending the opening sequence"
        case .paired: "Paired"
        case .failed: "Not paired"
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.vertical, 6)
    }
}
