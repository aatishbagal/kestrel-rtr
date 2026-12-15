import BikeKit
import SwiftData
import SwiftUI

extension EnvironmentValues {
    // True for every screen that runs on demo mode's services.
    @Entry var isDemoMode = false
}

// Labels demo mode at the top of every tab, with the way out. The ride screen has no room to spare and is one tap
// from the tabs, so it says Demo in its title instead.
struct DemoBanner: View {
    @Environment(DemoMode.self) private var demoMode: DemoMode?

    @State private var isConfirmingExit = false

    var body: some View {
        HStack(spacing: BentoGrid.spacing) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title
                    Text("Simulated bike, sample data")
                        .font(.kestrelCaption)
                        .foregroundStyle(Color.boneSecondary)
                }
                title
            }
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Demo mode. Simulated bike and sample data.")
            Spacer(minLength: 0)
            Button {
                isConfirmingExit = true
            } label: {
                Text("Exit demo")
                    .font(.kestrelSecondaryLabel.weight(.semibold))
                    .lineLimit(1)
                    .settingsRowHeight()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .exitDemoDialog(isPresented: $isConfirmingExit) {
                demoMode?.exit()
            }
        }
        .foregroundStyle(Color.bone)
        .padding(.horizontal, 16)
        .background(Color.box, in: Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var title: some View {
        Text("Demo")
            .font(.kestrelLabelEmphasized)
    }
}

extension View {
    func exitDemoDialog(isPresented: Binding<Bool>, exit: @escaping () -> Void) -> some View {
        confirmationDialog("Exit demo?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Exit demo", role: .destructive, action: exit)
            Button("Stay in demo", role: .cancel) {}
        } message: {
            Text("The sample data and any changes you made to it are removed. Your own rides and garage are as you left them.")
        }
    }

    func demoBanner() -> some View {
        modifier(DemoBannerModifier())
    }
}

extension String {
    func labelledDemo(_ isDemoMode: Bool) -> String {
        isDemoMode ? "Demo · \(self)" : self
    }
}

private struct DemoBannerModifier: ViewModifier {
    @Environment(\.isDemoMode) private var isDemoMode

    func body(content: Content) -> some View {
        if isDemoMode {
            VStack(spacing: 0) {
                DemoBanner()
                content
            }
            .background(Color.background)
        } else {
            content
        }
    }
}

// Home's way into demo mode, shown while no bike is paired.
struct TryWithoutBikeCard: View {
    @Environment(\.isDemoMode) private var isDemoMode
    @Environment(DemoMode.self) private var demoMode: DemoMode?
    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?

    var body: some View {
        if let demoMode, Self.isShown(connection?.state, isDemoMode: isDemoMode) {
            TryWithoutBikeBox(obstacle: demoMode.obstacle(), enter: demoMode.enter)
        }
    }

    static func isShown(_ state: BikeConnectionManagerState?, isDemoMode: Bool) -> Bool {
        !isDemoMode && state == .unpaired
    }
}

struct TryWithoutBikeBox: View {
    var obstacle: String?
    let enter: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pair your bike in Settings, or look around with a simulated bike and sample data.")
                .font(.kestrelLabelEmphasized)
                .fixedSize(horizontal: false, vertical: true)
            if let obstacle {
                GarageLine(obstacle)
            } else {
                Button(action: enter) {
                    Chip {
                        Text("Try without a bike")
                            .font(.kestrelLabelEmphasized)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Starts demo mode")
            }
        }
        .kestrelBox()
    }
}

struct DemoModeSettingsSection: View {
    @Environment(\.isDemoMode) private var isDemoMode
    @Environment(DemoMode.self) private var demoMode: DemoMode?

    @State private var isConfirmingExit = false

    var body: some View {
        if let demoMode {
            let obstacle = isDemoMode ? nil : demoMode.obstacle()
            SettingsGroup("Try without a bike") {
                SettingsToggle("Demo mode", isOn: Binding {
                    demoMode.isOn
                } set: { isOn in
                    if isOn {
                        demoMode.enter()
                    } else {
                        isConfirmingExit = true
                    }
                })
                .disabled(obstacle != nil)
                .exitDemoDialog(isPresented: $isConfirmingExit, exit: demoMode.exit)
                GarageLine(obstacle ?? "Shows Kestrel with a simulated bike and sample data. Your own rides, garage and settings are not touched, and Bluetooth is not used.")
                    .padding(.vertical, 6)
            }
        }
    }
}

// In place of a feature that needs a permission, a Watch or a bike.
struct DemoUnavailableRow: View {
    let title: String
    var detail: String?

    var body: some View {
        SettingsRow(title) {
            Text(Self.text)
        }
        if let detail {
            GarageLine(detail)
                .padding(.vertical, 6)
        }
    }

    static let text = "Not available in demo"
}

#if DEBUG
#Preview("Entry button") {
    VStack(spacing: BentoGrid.spacing) {
        TryWithoutBikeBox {}
        TryWithoutBikeBox(obstacle: "A ride is recording. End it before you start demo mode.") {}
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}

#Preview("Banner") {
    VStack {
        DemoBanner()
        DemoBanner()
            .dynamicTypeSize(.accessibility1)
        Spacer()
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}

#Preview("Home in demo") {
    @Previewable @State var services = try? AppServices.demo(defaultsName: "preview.demo")
    if let services {
        HomeView(session: services.rideRecording) { _ in }
            .demoBanner()
            .environment(\.isDemoMode, true)
            .environment(services.bikeService)
            .environment(services.lastKnownBike)
            .environment(services.theme)
            .kestrelThemed()
            .defaultAppStorage(services.defaults)
            .modelContainer(services.modelContainer)
            .preferredColorScheme(.dark)
            .task { services.start() }
    }
}
#endif
