import SwiftUI

nonisolated enum PullReveal {
    static let distance: CGFloat = 96
    // How much further Home is pulled, once its mark is open, to fill the bar under it.
    static let barDistance: CGFloat = distance * 0.6
    static let hapticSteps = 8
    static let completion = SensoryFeedback.impact(flexibility: .rigid, intensity: 0.8)

    // How far the content is pulled past its end. `fullHeight` is the scroll view's own height, safe areas included;
    // ScrollGeometry's containerSize leaves them out.
    static func overscroll(offset: CGFloat, contentHeight: CGFloat, topInset: CGFloat, bottomInset: CGFloat, fullHeight: CGFloat) -> CGFloat {
        let end = max(contentHeight + bottomInset - fullHeight, -topInset)
        return max(offset - end, 0)
    }

    // Soft taps that strengthen as a reveal builds, then one hard tap when it completes; nothing on the way back.
    static func feedback(from old: Int, to new: Int) -> SensoryFeedback? {
        guard new > old, new > 0 else { return nil }
        if new >= hapticSteps {
            return completion
        }
        return .impact(flexibility: .soft, intensity: 0.3 + 0.7 * Double(new) / Double(hapticSteps))
    }
}

// How far one pull has come: first the mark opens, then the bar fills. Both run from 0 to 1.
nonisolated struct PullProgress: Equatable {
    var mark = 0.0
    var bar = 0.0

    init(overscroll: CGFloat) {
        mark = Self.fraction(overscroll, of: PullReveal.distance)
        bar = Self.fraction(overscroll - PullReveal.distance, of: PullReveal.barDistance)
    }

    private static func fraction(_ overscroll: CGFloat, of distance: CGFloat) -> Double {
        min(max(overscroll / distance, 0), 1)
    }
}

// Lets one pull fill the bar once. It is armed again only after the finger has lifted and the content is back at rest.
nonisolated struct PullLatch: Equatable {
    enum Phase {
        case armed
        case filled
        case returning
    }

    // The content settles a fraction of a point away from its end.
    static let restTolerance: CGFloat = 1

    private(set) var phase = Phase.armed

    // True at the moment the bar fills under the finger.
    mutating func update(overscroll: CGFloat, isDragging: Bool) -> Bool {
        switch phase {
        case .armed:
            guard isDragging, PullProgress(overscroll: overscroll).bar >= 1 else { return false }
            phase = .filled
            return true
        case .filled, .returning:
            if phase == .filled, !isDragging {
                phase = .returning
            }
            if phase == .returning, overscroll <= Self.restTolerance {
                phase = .armed
            }
            return false
        }
    }

    // The bar stays full while the finger that filled it is down, and empty until the latch is armed again.
    func bar(_ progress: PullProgress) -> Double {
        switch phase {
        case .armed: progress.bar
        case .filled: 1
        case .returning: 0
        }
    }
}

// A vertical scroll view that shows `reveal` in the gap opened by pulling past the end of its content.
// Progress runs from 0 to 1 over `PullReveal.distance` and only while the finger is down, so a fling
// that bounces off the end shows nothing and letting go hides it straight away. With `onBarFilled` the same
// pull goes on to fill a bar.
struct PullRevealScrollView<Content: View, Reveal: View>: View {
    private let content: Content
    private let reveal: (PullProgress) -> Reveal
    private let onBarFilled: (() -> Void)?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var overscroll: CGFloat = 0
    @State private var isDragging = false
    @State private var latch = PullLatch()
    @State private var fillCount = 0

    init(@ViewBuilder content: () -> Content, @ViewBuilder reveal: @escaping (Double) -> Reveal) {
        self.content = content()
        self.reveal = { reveal($0.mark) }
        onBarFilled = nil
    }

    init(onBarFilled: @escaping () -> Void, @ViewBuilder content: () -> Content, @ViewBuilder reveal: @escaping (PullProgress) -> Reveal) {
        self.content = content()
        self.reveal = reveal
        self.onBarFilled = onBarFilled
    }

    var body: some View {
        ScrollView {
            content
                .overlay(alignment: .bottom) {
                    reveal(progress)
                        .alignmentGuide(.bottom) { $0[VerticalAlignment.center] - overscroll / 2 }
                        .animation(.smooth(duration: 0.25), value: isDragging)
                }
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            PullReveal.overscroll(
                offset: geometry.contentOffset.y,
                contentHeight: geometry.contentSize.height,
                topInset: geometry.contentInsets.top,
                bottomInset: geometry.contentInsets.bottom,
                fullHeight: geometry.visibleRect.height
            )
        } action: { _, overscroll in
            self.overscroll = overscroll
            updateLatch()
        }
        .onScrollPhaseChange { _, phase in
            isDragging = phase == .interacting
            updateLatch()
        }
        .sensoryFeedback(trigger: fillCount) { _, _ in
            isHapticsEnabled ? PullReveal.completion : nil
        }
        .sensoryFeedback(trigger: Int(progress.mark * Double(PullReveal.hapticSteps))) { old, new in
            isHapticsEnabled ? PullReveal.feedback(from: old, to: new) : nil
        }
    }

    private var progress: PullProgress {
        var progress = PullProgress(overscroll: isDragging ? overscroll : 0)
        progress.bar = latch.bar(progress)
        return progress
    }

    private func updateLatch() {
        guard let onBarFilled, latch.update(overscroll: overscroll, isDragging: isDragging) else { return }
        fillCount += 1
        onBarFilled()
    }
}
