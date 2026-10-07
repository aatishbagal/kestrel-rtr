import BikeKit
import SwiftData
import SwiftUI

struct SettingsView: View {
    let session: RideRecordingService
    let packetCapture: PacketCapture

    @AppStorage(SettingsKeys.detectsRidesAutomatically) private var detectsRidesAutomatically = true
    @AppStorage(SettingsKeys.isPhoneMounted) private var isPhoneMounted = false
    @AppStorage(SettingsKeys.voiceGuidance) private var voiceGuidance = true
    @AppStorage(SettingsKeys.avoidsTolls) private var avoidsTolls = false
    @AppStorage(SettingsKeys.avoidsHighways) private var avoidsHighways = false
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark

    @State private var isConfirmingForget = false
    @State private var isDeveloperCardPresented = false

    // The paired bike's name comes from the setup flow in milestone 4.
    private let bikeName = "RTR 200 4V"

    var body: some View {
        NavigationStack {
            PullRevealScrollView {
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    Text("Settings")
                        .font(.kestrelScreenTitle)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.bone)
                        .accessibilityAddTraits(.isHeader)
                    bike
                    rides
                    navigation
                    general
                    more
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            } reveal: { progress in
                ATSHPullReveal(progress: progress)
            }
            .background(Color.background)
            .toolbar(.hidden, for: .navigationBar)
        }
        .developerCard(isPresented: $isDeveloperCardPresented)
    }

    private var bike: some View {
        SettingsGroup("Bike") {
            SettingsRow(bikeName) {
                Text(connectionText)
                    .foregroundStyle(session.status.connection == .connected ? Color.bone : Color.boneSecondary)
            }
            // The photo picker with background removal arrives with the setup flow in milestone 4.
            SettingsRow("Bike photo") {
                Text("Default")
            }
            // Pairing arrives with real Bluetooth in milestone 4.
            ActionRow("Re-pair") {}
                .disabled(true)
            ActionRow("Forget bike") {
                isConfirmingForget = true
            }
            .confirmationDialog("Forget \(bikeName)?", isPresented: $isConfirmingForget, titleVisibility: .visible) {
                Button("Forget bike", role: .destructive) {
                    // No bike is really paired until milestone 4, so there is nothing to forget yet.
                }
            } message: {
                Text("Kestrel stops connecting to this bike until you pair it again.")
            }
        }
    }

    private var rides: some View {
        SettingsGroup("Rides") {
            SettingsToggle("Detect rides automatically", isOn: $detectsRidesAutomatically)
            SettingsToggle("Phone mounted", isOn: $isPhoneMounted)
            // Sensor calibration arrives with ride recording in milestone 6.
            ActionRow("Calibrate sensors") {}
                .disabled(true)
        }
    }

    // Stored preferences only; the navigation engine that reads them arrives in milestone 5.
    private var navigation: some View {
        SettingsGroup("Navigation") {
            SettingsToggle("Voice guidance", isOn: $voiceGuidance)
            SettingsToggle("Avoid tolls", isOn: $avoidsTolls)
            SettingsToggle("Avoid highways", isOn: $avoidsHighways)
            SettingsRow("Units") {
                Text("Kilometres")
            }
        }
    }

    private var general: some View {
        SettingsGroup("General") {
            SettingsToggle("Haptics", isOn: $isHapticsEnabled)
            HStack {
                Text("Appearance")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppearancePreference.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
            }
            .settingsRowHeight()
            .sensoryFeedback(trigger: appearance) { _, _ in
                isHapticsEnabled ? .selection : nil
            }
            // The Watch app arrives in milestone 8.
            SettingsRow("Apple Watch") {
                Text("Not set up")
            }
        }
    }

    private var more: some View {
        SettingsGroup("More") {
            NavigationRow("About and licences") {
                AboutView()
            }
            ActionRow("Developer") {
                showDeveloperCard($isDeveloperCardPresented)
            }
            NavigationRow("Developer tools") {
                DeveloperView(capture: packetCapture)
            }
        }
    }

    private var connectionText: String {
        switch session.status.connection {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        }
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            Text(title)
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .font(.kestrelLabel)
            .kestrelBox()
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            trailing
                .foregroundStyle(Color.boneSecondary)
        }
        .settingsRowHeight()
        .accessibilityElement(children: .combine)
    }
}

extension SettingsRow where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title) { EmptyView() }
    }
}

struct SettingsToggle: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .settingsRowHeight()
    }
}

struct ActionRow: View {
    let title: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            SettingsRow(title)
                .foregroundStyle(isEnabled ? Color.bone : Color.boneTertiary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct NavigationRow<Destination: View>: View {
    let title: String
    let destination: Destination

    init(_ title: String, @ViewBuilder destination: () -> Destination) {
        self.title = title
        self.destination = destination()
    }

    var body: some View {
        NavigationLink {
            destination
        } label: {
            SettingsRow(title) {
                Image(systemName: "chevron.right")
                    .font(.kestrelMeta.weight(.semibold))
                    .foregroundStyle(Color.boneTertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    func settingsRowHeight() -> some View {
        frame(minHeight: 44)
    }
}

#Preview(traits: .seededData) {
    @Previewable @Environment(\.modelContext) var modelContext
    let bikeService = MockBikeService()
    let session = RideRecordingService(bikeService: bikeService, locationProvider: CoreLocationProvider(), modelContext: modelContext)
    SettingsView(session: session, packetCapture: PacketCapture(bikeService: bikeService))
        .preferredColorScheme(.dark)
        .task {
            bikeService.start()
            await session.run()
        }
}
