import SwiftUI
import WatchLink

struct IdlePage: View {
    let content: IdlePageContent

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(content.title)
                    .font(.kestrelLabelEmphasized)
                    .foregroundStyle(Color.bone)
                if let detail = content.detail {
                    Text(detail)
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Idle") {
    WatchPreview(sample: "idle")
}

#Preview("Ride ended") {
    WatchPreview(sample: "ended")
}
