import SwiftUI

struct SlideToConfirm: View {
    enum Appearance {
        case onDark
        case onLight
    }

    let title: String
    let systemImage: String
    var appearance = Appearance.onDark
    let completionFeedback: SensoryFeedback
    let action: () -> Void

    @State private var offset: CGFloat = 0
    @State private var isConfirmed = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 76
    private static let inset: CGFloat = 6
    private static let hapticSteps = 12

    var body: some View {
        GeometryReader { proxy in
            let knob = Self.height - Self.inset * 2
            let travel = max(proxy.size.width - knob - Self.inset * 2, 1)
            let progress = min(max(offset / travel, 0), 1)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)

                Text(title)
                    .font(.kestrelLabelEmphasized)
                    .foregroundStyle(Color.boneSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, knob)
                    .opacity(1 - progress * 1.6)

                Image(systemName: systemImage)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .frame(width: knob, height: knob)
                    .background(Color.bone, in: Circle())
                    .scaleEffect(offset > 0 && !isConfirmed ? 1.06 : 1)
                    .offset(x: Self.inset + offset)
                    .gesture(drag(travel: travel))
            }
            .sensoryFeedback(trigger: Int(progress * Double(Self.hapticSteps))) { old, new in
                guard new > old, !isConfirmed else { return nil }
                return .impact(flexibility: .soft, intensity: 0.3 + 0.7 * Double(new) / Double(Self.hapticSteps))
            }
            .sensoryFeedback(completionFeedback, trigger: isConfirmed) { _, confirmed in confirmed }
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: title) { confirm() }
    }

    private func drag(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard !isConfirmed else { return }
                offset = min(max(value.translation.width, 0), travel)
            }
            .onEnded { _ in
                guard !isConfirmed else { return }
                if offset >= travel * 0.9 {
                    withAnimation(.snappy) {
                        offset = travel
                    }
                    confirm()
                } else {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .bouncy) {
                        offset = 0
                    }
                }
            }
    }

    private func confirm() {
        isConfirmed = true
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            action()
            isConfirmed = false
            offset = 0
        }
    }

    private var trackColor: Color {
        appearance == .onDark ? .box : .ink
    }
}

#Preview {
    VStack(spacing: 24) {
        SlideToConfirm(title: "Slide to end ride", systemImage: "stop.fill", completionFeedback: .stop) {}
        SlideToConfirm(title: "Slide to start", systemImage: "play.fill", appearance: .onLight, completionFeedback: .start) {}
            .kestrelLightBox()
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
