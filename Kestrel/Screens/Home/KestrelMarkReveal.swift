import SwiftUI

// The mark that opens like wings when Home is pulled past its end: visible from the centre
// first, then fading in outwards to both wing tips as `progress` goes from 0 to 1.
struct KestrelMarkReveal: View {
    let progress: Double

    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 44

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let feather = 0.14

    var body: some View {
        Image(.kestrelMark)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .mask {
                if reduceMotion {
                    Rectangle()
                } else {
                    wingMask
                }
            }
            .scaleEffect(reduceMotion ? 1 : 0.9 + 0.1 * progress)
            .opacity(min(progress * 2, 1))
            .accessibilityHidden(true)
    }

    private var wingMask: some View {
        let half = progress / 2
        return LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .clear, location: max(0.5 - half - Self.feather, 0)),
                .init(color: .black, location: 0.5 - half),
                .init(color: .black, location: 0.5 + half),
                .init(color: .clear, location: min(0.5 + half + Self.feather, 1)),
                .init(color: .clear, location: 1),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

#Preview {
    VStack(spacing: 32) {
        ForEach([0.15, 0.4, 0.7, 1], id: \.self) { progress in
            KestrelMarkReveal(progress: progress)
        }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
