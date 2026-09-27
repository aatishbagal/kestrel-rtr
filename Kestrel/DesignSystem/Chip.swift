import SwiftUI

struct Chip<Content: View>: View {
    var cornerRadius: CGFloat = KestrelRadius.tile
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(14)
            .foregroundStyle(Color.bone)
            .background(Color.boxRaised, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        Text("Pinned")
            .font(.kestrelLabelEmphasized)
        HStack(spacing: 10) {
            Chip {
                VStack(alignment: .leading) {
                    Text("Parked · 2 hr")
                        .font(.kestrelCaption)
                        .foregroundStyle(Color.boneSecondary)
                    Text("Balaji Nagar")
                        .font(.kestrelSecondaryLabel)
                }
            }
            Chip {
                Label("Home", systemImage: "house")
                    .font(.kestrelSecondaryLabel)
            }
        }
    }
    .kestrelBox()
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
