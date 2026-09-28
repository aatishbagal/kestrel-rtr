import SwiftUI

struct AboutView: View {
    private static let repositoryURL = URL(string: "https://github.com/aatishbagal/kestrel-rtr")!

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
                    .accessibilityElement(children: .combine)
                    Text("Kestrel is an independent project and is not affiliated with, endorsed by, or connected to TVS Motor Company.")
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                }
                .kestrelBox()

                Link(destination: Self.repositoryURL) {
                    HStack {
                        Text("Source code on GitHub")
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
                .accessibilityHint("Opens github.com in Safari")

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
