import SwiftUI

// The mark that opens like wings when Home is pulled past its end: visible from the centre
// first, then fading in outwards to both wing tips as `progress` goes from 0 to 1. Pulling on fills the bar under it,
// and a full bar switches the colour theme.
struct KestrelMarkReveal: View {
    static let barWidth: CGFloat = 64
    static let barHeight: CGFloat = 4
    nonisolated static let barSpacing: CGFloat = 12

    let progress: Double
    var bar = 0.0

    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 44

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let feather = 0.14
    // The bar fades in over this share of its own pull, while the mark makes room for it.
    private static let barFadeIn = 0.1

    var body: some View {
        mark
            // Hangs below the mark, so the mark opens exactly in the centre of the gap.
            .overlay(alignment: .bottom) {
                progressBar
                    .alignmentGuide(.bottom) { $0[.top] - Self.barSpacing }
            }
            .offset(y: -(Self.barSpacing + Self.barHeight) / 2 * barPresence)
            .accessibilityHidden(true)
    }

    private var barPresence: Double {
        min(bar / Self.barFadeIn, 1)
    }

    private var progressBar: some View {
        Rectangle()
            .fill(Color.boxRaised)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.bone)
                    .frame(width: Self.barWidth * bar)
            }
            .frame(width: Self.barWidth, height: Self.barHeight)
            .clipShape(Capsule())
            .opacity(barPresence)
    }

    private var mark: some View {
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
        ForEach([0.05, 0.5, 1], id: \.self) { bar in
            KestrelMarkReveal(progress: 1, bar: bar)
        }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
