import SwiftUI

// The monogram that traces itself as Settings is pulled past its end, filling in once the pull completes.
// When the fill has finished, a small "aatish.io" fades in under it.
struct ATSHPullReveal: View {
    let progress: Double

    // The fill's own duration, so the address appears only once the mark is solid.
    private static let fill = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.4)
    private static let addressDelay = 0.4

    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 40
    @ScaledMetric(relativeTo: .caption) private var addressSpacing: CGFloat = 6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isComplete = progress >= 1
        ATSHMarkView(trace: reduceMotion ? 1 : progress, isFilled: isComplete)
            .frame(height: height)
            // Hangs below the mark without moving it off the centre of the gap.
            .overlay(alignment: .bottom) {
                Text(verbatim: "aatish.io")
                    .font(.kestrelCaption)
                    .foregroundStyle(Color.boneSecondary)
                    .fixedSize()
                    .alignmentGuide(.bottom) { $0[.top] - addressSpacing }
                    .opacity(isComplete ? 1 : 0)
                    .animation(isComplete ? .easeOut(duration: 0.25).delay(Self.addressDelay) : nil, value: isComplete)
            }
            .scaleEffect(reduceMotion ? 1 : 0.9 + 0.1 * progress)
            .opacity(min(progress * 3, 1))
            .animation(Self.fill, value: isComplete)
            .accessibilityHidden(true)
    }
}
