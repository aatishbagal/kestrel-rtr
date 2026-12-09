import SwiftUI

// The Kestrel mark in its own colours, sized to sit beside body text like a symbol would.
struct KestrelMarkIcon: View {
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 13

    var body: some View {
        Image(.kestrelMark)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .accessibilityHidden(true)
    }
}
