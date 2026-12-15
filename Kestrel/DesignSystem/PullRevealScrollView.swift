import SwiftUI

nonisolated enum PullReveal {
    static let distance: CGFloat = 96
    static let hapticSteps = 8

    // Soft taps that strengthen as a reveal builds, then one hard tap when it completes; nothing on the way back.
    static func feedback(from old: Int, to new: Int) -> SensoryFeedback? {
        guard new > old, new > 0 else { return nil }
        if new >= hapticSteps {
            return .impact(flexibility: .rigid, intensity: 0.8)
        }
        return .impact(flexibility: .soft, intensity: 0.3 + 0.7 * Double(new) / Double(hapticSteps))
    }
}

// Lets one pull open the reveal once. It is armed again only after the finger has lifted and the content has gone back.
nonisolated struct PullLatch: Equatable {
    private(set) var isArmed = true
    private var hasLifted = false

    // True at the moment the reveal is fully open under the finger, together with the hard tap.
    mutating func update(overscroll: CGFloat, isDragging: Bool) -> Bool {
        if isArmed {
            guard isDragging, overscroll >= PullReveal.distance else { return false }
            isArmed = false
            hasLifted = false
            return true
        }
        if !isDragging {
            hasLifted = true
        }
        if hasLifted, overscroll <= 0 {
            isArmed = true
        }
        return false
    }
}

// A vertical scroll view that shows `reveal` in the gap opened by pulling past the end of its content.
// Progress runs from 0 to 1 over `PullReveal.distance` and only while the finger is down, so a fling
// that bounces off the end shows nothing and letting go hides it straight away. `onOpened` runs once per pull, when the reveal is fully open.
struct PullRevealScrollView<Content: View, Reveal: View>: View {
    private let content: Content
    private let reveal: (Double) -> Reveal
    private let onOpened: (() -> Void)?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var overscroll: CGFloat = 0
    @State private var isDragging = false
    @State private var latch = PullLatch()

    init(onOpened: (() -> Void)? = nil, @ViewBuilder content: () -> Content, @ViewBuilder reveal: @escaping (Double) -> Reveal) {
        self.content = content()
        self.reveal = reveal
        self.onOpened = onOpened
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
            // containerSize leaves the safe areas out, so the pull starts counting a little past the end. That is the feel we want.
            let maxOffset = max(geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height, -geometry.contentInsets.top)
            return max(geometry.contentOffset.y - maxOffset, 0)
        } action: { _, overscroll in
            self.overscroll = overscroll
            updateLatch()
        }
        .onScrollPhaseChange { _, phase in
            isDragging = phase == .interacting
            updateLatch()
        }
        .sensoryFeedback(trigger: Int(progress * Double(PullReveal.hapticSteps))) { old, new in
            isHapticsEnabled ? PullReveal.feedback(from: old, to: new) : nil
        }
    }

    private var progress: Double {
        guard isDragging else { return 0 }
        return min(max(overscroll / PullReveal.distance, 0), 1)
    }

    private func updateLatch() {
        guard let onOpened, latch.update(overscroll: overscroll, isDragging: isDragging) else { return }
        onOpened()
    }
}
