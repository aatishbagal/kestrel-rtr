import BikeKit
import BikeProtocol
import SwiftUI

// What the cluster's phone status (the X record) carries in the opening sequence. Read once when the
// sequence is built, so a change takes effect the next time the bike connects. Off and Off send what Kestrel
// always sent (58 00 04 00 00 00). Stored in this device's UserDefaults only.
struct ClusterPhoneStatusSection: View {
    @AppStorage(SettingsKeys.clusterSignalBars) private var signalBars = ClusterSignalBarsSetting.off
    @AppStorage(SettingsKeys.clusterNetworkType) private var networkType = ClusterNetworkTypeSetting.off
    @AppStorage(SettingsKeys.clusterFiveGPolicy) private var fiveGPolicy = FiveGNetworkPolicy.standard
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true
    @Environment(DeveloperMode.self) private var developerMode: DeveloperMode?
    @Environment(\.isDemoMode) private var isDemoMode

    var body: some View {
        if isDemoMode {
            SettingsGroup("Cluster phone status") {
                DemoUnavailableRow(title: "Phone status")
            }
        } else {
            pickers
        }
    }

    private var pickers: some View {
        SettingsGroup("Cluster phone status") {
            pickerRow("Signal bars", selection: $signalBars, options: ClusterSignalBarsSetting.allCases, label: Self.signalTitle)
            note("iOS does not tell apps the signal strength, so Kestrel shows a fixed value on the cluster.")
            pickerRow("Network type", selection: $networkType, options: ClusterNetworkTypeSetting.allCases) { $0.title }
            if networkType == .automatic {
                pickerRow("On 5G", selection: $fiveGPolicy, options: FiveGNetworkPolicy.allCases, label: Self.fiveGTitle)
            }
            note("Shows 4G or 3G on the cluster from your phone's network. Takes effect next time the bike connects.")
            // The Developer screen is only reachable in Developer mode, so only then does the note point to it.
            note(developerMode?.isOn == true
                ? "Not yet confirmed on every cluster. Use the test on the Developer screen first."
                : "Not yet confirmed on every cluster.")
        }
    }

    static func signalTitle(_ setting: ClusterSignalBarsSetting) -> String {
        setting == .off ? "Off" : "Fixed \(setting.rawValue)"
    }

    static func fiveGTitle(_ policy: FiveGNetworkPolicy) -> String {
        switch policy {
        case .showAsFourG: "Show 5G as 4G (unverified)"
        case .showNothing: "Show nothing on 5G"
        }
    }

    private func pickerRow<Value: Hashable>(_ title: String, selection: Binding<Value>, options: [Value], label: @escaping (Value) -> String) -> some View {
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

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.vertical, 6)
    }
}

#Preview {
    ScrollView {
        ClusterPhoneStatusSection()
            .padding()
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}
