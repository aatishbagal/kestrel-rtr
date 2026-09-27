import SwiftUI

struct PlaceholderScreen: View {
    let title: String

    var body: some View {
        ScrollView {
            Text(title)
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
        }
        .background(Color.background)
    }
}

#Preview {
    PlaceholderScreen(title: "Home")
        .preferredColorScheme(.dark)
}
