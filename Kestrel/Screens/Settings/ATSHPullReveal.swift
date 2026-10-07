import SwiftUI

// The monogram that traces itself as Settings is pulled past its end, filling in once the pull completes.
struct ATSHPullReveal: View {
    let progress: Double

    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 40

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isComplete = progress >= 1
        ATSHMarkView(trace: reduceMotion ? 1 : progress, isFilled: isComplete)
            .frame(height: height)
            .scaleEffect(reduceMotion ? 1 : 0.9 + 0.1 * progress)
            .opacity(min(progress * 3, 1))
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.4), value: isComplete)
            .accessibilityHidden(true)
    }
}
