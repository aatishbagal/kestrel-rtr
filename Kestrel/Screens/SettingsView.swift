import BikeKit
import RideActivity
import SwiftData
import SwiftUI

struct SettingsView: View {
    let session: RideRecordingService
    let packetCapture: PacketCapture
    var openGarage: () -> Void = {}

    @AppStorage(SettingsKeys.detectsRidesAutomatically) private var detectsRidesAutomatically = true
    @AppStorage(SettingsKeys.isPhoneMounted) private var isPhoneMounted = false
    @AppStorage(SettingsKeys.voiceGuidance) private var voiceGuidance = true
    @AppStorage(SettingsKeys.avoidsTolls) private var avoidsTolls = false
    @AppStorage(SettingsKeys.avoidsHighways) private var avoidsHighways = false
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true
    @AppStorage(SettingsKeys.appearance) private var appearance = AppearancePreference.dark
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @AppStorage(SettingsKeys.bikePaired) private var isBikePaired = false
    @AppStorage(SettingsKeys.connectsAutomatically) private var connectsAutomatically = true
    @AppStorage(SettingsKeys.watchSendsRides) private var watchSendsRides = true
    @AppStorage(SettingsKeys.watchHapticCues) private var watchHapticCues = true

    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?
    @Environment(KestrelBikeService.self) private var bikeService: KestrelBikeService?
    @Environment(WatchSyncService.self) private var watchSync: WatchSyncService?
    @Environment(DeveloperMode.self) private var developerMode: DeveloperMode?
    @Environment(DemoMode.self) private var demoMode: DemoMode?
    @Environment(ThemeStore.self) private var theme: ThemeStore?
    @Environment(\.isDemoMode) private var isDemoMode

    @State private var isConfirmingForget = false
    @State private var isPairing = false
    @State private var entersDemoAfterPairing = false

    @Query private var bikes: [Bike]

    private var bikeName: String {
        bikes.displayName
    }

    var body: some View {
        NavigationStack {
            PullRevealScrollView {
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    Text("Settings")
                        .font(.kestrelScreenTitle)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.bone)
                        .accessibilityAddTraits(.isHeader)
                    if isDemoMode {
                        demoBike
                    } else {
                        bike
                    }
                    ClusterGreetingSection()
                    ClusterPhoneStatusSection()
                    rides
                    FuelSettingsSection(openGarage: openGarage)
                    DocumentSettingsSection()
                    navigation
                    NotificationSettingsSection()
                    general
                    if isDemoMode {
                        SettingsGroup("Apple Watch") {
                            DemoUnavailableRow(title: "Kestrel on Watch")
                        }
                    } else {
                        watch
                    }
                    DemoModeSettingsSection()
                    more
                    if developerMode?.isOn == true {
                        developer
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            } reveal: { progress in
                ATSHPullReveal(progress: progress)
            }
            .background(Color.background)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var demoBike: some View {
        SettingsGroup("My bike") {
            SettingsRow(bikeName) {
                Text("Simulated")
            }
            BikeNameRow()
            DemoUnavailableRow(title: "Pairing")
        }
    }

    private var bike: some View {
        let text = BikeConnectionText.settings(
            connection?.state,
            isStalled: connection?.isStreamStalled ?? false,
            showsPairingPrompt: connection?.showsPairingPrompt ?? false,
            showsDetails: isDeveloperModeOn
        )
        return SettingsGroup("My bike") {
            SettingsRow(isBikePaired ? bikeName : "No bike paired") {
                Text(text.status)
                    .foregroundStyle(text.isActive ? Color.bone : Color.boneSecondary)
            }
            if let note = text.note, bikeSource == .real {
                Text(note)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .padding(.vertical, 6)
            }
            BikeNameRow()
            // The photo picker with background removal arrives with the bike setup flow.
            SettingsRow("Bike photo") {
                Text("Default")
            }
            if isBikePaired {
                SettingsToggle("Connect automatically", isOn: $connectsAutomatically)
                    .onChange(of: connectsAutomatically) {
                        connection?.connectsAutomaticallyChanged()
                    }
                if case .failed = connection?.state {
                    ActionRow("Retry") {
                        connection?.retry()
                    }
                }
                if connection?.state == .pausedByOwner {
                    ActionRow("Reconnect") {
                        connection?.resume()
                    }
                }
            }
            ActionRow(isBikePaired ? "Re-pair" : "Pair bike") {
                isPairing = true
            }
            .disabled(connection == nil)
            if isBikePaired {
                ActionRow("Forget bike") {
                    isConfirmingForget = true
                }
                .confirmationDialog("Forget \(bikeName)?", isPresented: $isConfirmingForget, titleVisibility: .visible) {
                    Button("Forget bike", role: .destructive) {
                        connection?.forget()
                    }
                } message: {
                    Text(isDeveloperModeOn
                        ? "Kestrel stops connecting to this bike until you pair it again, and switches to demo data."
                        : "Kestrel stops connecting to this bike until you pair it again.")
                }
            }
        }
        .sheet(isPresented: $isPairing, onDismiss: pairingClosed) {
            if let connection {
                BikePairingSheet(manager: connection) {
                    entersDemoAfterPairing = true
                    isPairing = false
                }
            }
        }
    }

    private func pairingClosed() {
        connection?.endPairing()
        if entersDemoAfterPairing {
            entersDemoAfterPairing = false
            demoMode?.enter()
        }
    }

    private var isDeveloperModeOn: Bool {
        developerMode?.isOn ?? false
    }

    private var usesDemoData: Binding<Bool> {
        Binding {
            bikeSource == .mock
        } set: { isOn in
            bikeSource = isOn ? .mock : .real
        }
    }

    private var rides: some View {
        SettingsGroup("Rides") {
            SettingsToggle("Detect rides automatically", isOn: $detectsRidesAutomatically)
            SettingsToggle("Phone mounted", isOn: $isPhoneMounted)
            // Sensor calibration arrives with ride recording in milestone 6.
            ActionRow("Calibrate sensors") {}
                .disabled(true)
            AllRidesExportRows()
        }
    }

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
            if let theme, Font.isPanchangAvailable {
                titleFont(theme)
            }
        }
    }

    private func titleFont(_ theme: ThemeStore) -> some View {
        HStack {
            Text("Title font")
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            Picker("Title font", selection: Binding { theme.typeface } set: { theme.select($0) }) {
                Text("SF Pro").tag(DisplayTypeface.system)
                Text("Panchang").tag(DisplayTypeface.panchang)
            }
        }
        .settingsRowHeight()
        .sensoryFeedback(trigger: theme.typeface) { _, _ in
            isHapticsEnabled ? .selection : nil
        }
    }

    private var watch: some View {
        let status = watchSync?.linkStatus ?? .unknown
        return SettingsGroup("Apple Watch") {
            SettingsRow("Watch") {
                Text(status.pairedText)
            }
            SettingsRow("Kestrel on Watch") {
                Text(status.installedText)
            }
            SettingsRow("Link") {
                Text(status.reachableText)
            }
            SettingsToggle("Send rides to Apple Watch", isOn: $watchSendsRides)
            SettingsToggle("Haptic turn cues", isOn: $watchHapticCues)
        }
    }

    private var more: some View {
        SettingsGroup("More") {
            NavigationRow("About and licences") {
                AboutView()
            }
        }
    }

    // Shown only in Developer mode, which is turned on from the version row in About.
    private var developer: some View {
        SettingsGroup("Developer") {
            SettingsToggle("Developer mode", isOn: developerModeIsOn)
            SettingsToggle("Use demo data", isOn: usesDemoData)
            if let note = BikeConnectionText.demoFallbackNote(source: bikeSource, radio: bikeService?.real.radioState) {
                Text(note)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .padding(.vertical, 6)
            }
            NavigationRow("Developer tools") {
                DeveloperView(capture: packetCapture)
            }
            Text("Turning Developer mode off hides these tools and demo data and puts Kestrel back on the real bike.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.vertical, 6)
        }
    }

    private var developerModeIsOn: Binding<Bool> {
        Binding {
            developerMode?.isOn ?? false
        } set: { isOn in
            if isOn {
                developerMode?.turnOn()
            } else {
                developerMode?.turnOff()
            }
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

#if DEBUG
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
#endif
