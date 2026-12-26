import BikeKit
import SwiftUI

struct AboutView: View {
    private static let repositoryURL = URL(string: "https://github.com/aatishbagal/kestrel-rtr")!
    private static let privacyPolicyURL = URL(string: "https://kestrel.aatish.io/privacy")!

    @Environment(DeveloperMode.self) private var developerMode: DeveloperMode?
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true
    @State private var tapCounter = DeveloperModeTapCounter()
    @State private var developerModeMessage: String?
    @State private var turnedOnCount = 0
    @State private var isDeveloperCardPresented = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                Text("About")
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(appName)
                            .font(.kestrelLabelEmphasized)
                        Text(versionText)
                            .font(.kestrelSecondaryLabel)
                            .foregroundStyle(Color.boneSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: versionTapped)
                    .accessibilityElement(children: .combine)
                    .sensoryFeedback(trigger: turnedOnCount) { _, _ in
                        isHapticsEnabled ? .success : nil
                    }
                    if let developerModeMessage {
                        Text(developerModeMessage)
                            .font(.kestrelSecondaryLabel)
                            .foregroundStyle(Color.bone)
                    }
                    Text("Kestrel is an independent project and is not affiliated with, endorsed by, or connected to TVS Motor Company.")
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                }
                .kestrelBox()

                ExternalLinkRow(title: "Source code on GitHub", destination: Self.repositoryURL)
                    .accessibilityHint("Opens github.com in Safari")

                ExternalLinkRow(title: "Privacy policy", destination: Self.privacyPolicyURL)
                    .accessibilityHint("Opens kestrel.aatish.io in Safari")

                Button {
                    showDeveloperCard($isDeveloperCardPresented)
                } label: {
                    Text("About Developer")
                        .font(.kestrelLabel)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                        .kestrelBox()
                }
                .buttonStyle(.plain)

                Text("Licences")
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: 16) {
                    LicenceEntry(
                        title: appName,
                        detail: "Open source under the Apache License 2.0."
                    )
                    LicenceEntry(
                        title: "Panchang typeface",
                        detail: "By Indian Type Foundry, via Fontshare, used under its free font licence."
                    )
                }
                .kestrelBox()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
        .developerCard(isPresented: $isDeveloperCardPresented)
    }

    // Seven taps in a row on the version row turn Developer mode on. Nothing is shown while counting.
    private func versionTapped() {
        guard let developerMode else { return }
        let message: String
        switch tapCounter.tap(at: .now, isOn: developerMode.isOn) {
        case .counting:
            return
        case .turnedOn:
            developerMode.turnOn()
            turnedOnCount += 1
            message = "Developer mode is on. Its tools are at the end of Settings."
        case .alreadyOn:
            message = "Developer mode is already on."
        }
        developerModeMessage = message
        AccessibilityNotification.Announcement(message).post()
    }

    private var appName: String {
        let info = Bundle.main.infoDictionary
        return info?["CFBundleDisplayName"] as? String ?? info?["CFBundleName"] as? String ?? "Kestrel"
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "Version \(version) (\(build))"
    }
}

private struct ExternalLinkRow: View {
    let title: String
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack {
                Text(title)
                    .font(.kestrelLabel)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.kestrelMeta.weight(.semibold))
                    .foregroundStyle(Color.boneTertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .kestrelBox()
        }
        .buttonStyle(.plain)
    }
}

private struct LicenceEntry: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.kestrelLabelEmphasized)
            Text(detail)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
    .preferredColorScheme(.dark)
}
