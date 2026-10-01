import CoreMotion
import SwiftUI

// How far the phone is tilted from where it was held, from -1 to 1 on each axis. The resting
// position slowly follows the phone, so a tilt that is held settles back to centre.
@Observable
final class DeviceTilt {
    private(set) var offset = CGSize.zero

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var rest: (x: Double, y: Double)?
    @ObservationIgnored private var smoothed = (x: 0.0, y: 0.0)

    private static let fullTilt = 0.35
    private static let smoothing = 0.15
    private static let recentring = 0.012

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let gravity = motion?.gravity else { return }
            let x = gravity.x
            let y = gravity.y
            MainActor.assumeIsolated {
                self?.update(x: x, y: y)
            }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        rest = nil
        smoothed = (0, 0)
        offset = .zero
    }

    private func update(x: Double, y: Double) {
        var rest = rest ?? (x, y)
        rest.x += (x - rest.x) * Self.recentring
        rest.y += (y - rest.y) * Self.recentring
        self.rest = rest
        smoothed.x += ((x - rest.x) / Self.fullTilt - smoothed.x) * Self.smoothing
        smoothed.y += ((y - rest.y) / Self.fullTilt - smoothed.y) * Self.smoothing
        offset = CGSize(width: min(max(smoothed.x, -1), 1), height: min(max(smoothed.y, -1), 1))
    }
}

// Shown over everything without the cover's own slide-up, so the card can make its own entrance.
// Present it with `showDeveloperCard(_:)` so the cover appears without sliding.
struct DeveloperCardPresenter: ViewModifier {
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isPresented) {
                DeveloperCardOverlay {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        isPresented = false
                    }
                }
                .presentationBackground(.clear)
            }
    }
}

extension View {
    func developerCard(isPresented: Binding<Bool>) -> some View {
        modifier(DeveloperCardPresenter(isPresented: isPresented))
    }
}

func showDeveloperCard(_ isPresented: Binding<Bool>) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
        isPresented.wrappedValue = true
    }
}

private struct DeveloperCardOverlay: View {
    let onDismiss: () -> Void

    @State private var isShown = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black
                .opacity(isShown ? 0.8 : 0)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            if isShown {
                DeveloperCard(close: close)
                    .padding(32)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .bouncy(duration: 0.45, extraBounce: 0.05)) {
                isShown = true
            }
        }
    }

    private func close() {
        withAnimation(.smooth(duration: 0.25)) {
            isShown = false
        } completion: {
            onDismiss()
        }
    }
}

private struct DeveloperCard: View {
    static let websiteURL = URL(string: "https://aatish.io")!
    static let repositoryURL = URL(string: "https://github.com/aatishbagal/kestrel-rtr")!

    let close: () -> Void

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var tilt = DeviceTilt()
    @State private var trace = 0.0
    @State private var isFilled = false
    @State private var traceStep = 0

    @ScaledMetric(relativeTo: .largeTitle) private var markHeight: CGFloat = 48

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let traceDuration = 1.2
    private static let fillDuration = 0.4
    private static let traceCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.23, y: 1), endControlPoint: UnitPoint(x: 0.32, y: 1))
    private static let backgroundParallax: CGFloat = 15
    private static let contentParallax: CGFloat = 5
    private static let maxRotation = 6.0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous)
        content
            .offset(x: tilt.offset.width * Self.contentParallax, y: -tilt.offset.height * Self.contentParallax)
            .padding(24)
            .frame(maxWidth: 320)
            .background {
                Color.background
                    .overlay {
                        Image(.developerBackground)
                            .resizable()
                            .scaledToFill()
                            .opacity(0.5)
                            .scaleEffect(1.2)
                            .offset(x: -tilt.offset.width * Self.backgroundParallax, y: tilt.offset.height * Self.backgroundParallax)
                            .accessibilityHidden(true)
                    }
                    .clipShape(shape)
            }
            .rotation3DEffect(.degrees(tilt.offset.height * Self.maxRotation), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .rotation3DEffect(.degrees(tilt.offset.width * Self.maxRotation), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .foregroundStyle(Color.bone)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape, close)
            .sensoryFeedback(trigger: traceStep) { old, new in
                isHapticsEnabled ? PullReveal.feedback(from: old, to: new) : nil
            }
            .task {
                if !reduceMotion {
                    tilt.start()
                }
                await playTrace()
            }
            .onDisappear {
                tilt.stop()
            }
    }

    private var content: some View {
        VStack(spacing: 0) {
            ATSHMarkView(trace: trace, isFilled: isFilled)
                .frame(height: markHeight)
                .padding(.bottom, 20)
            Text("About the developer")
                .font(.kestrelCaption)
                .textCase(.uppercase)
                .tracking(1.5)
                .foregroundStyle(Color.boneSecondary)
            Text("Aatish Bagal")
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .padding(.top, 6)
                .padding(.bottom, 24)
            VStack(spacing: BentoGrid.spacing) {
                Link(destination: Self.websiteURL) {
                    Text("aatish.io")
                }
                .buttonStyle(.kestrelLight)
                .accessibilityHint("Opens in Safari")
                Link(destination: Self.repositoryURL) {
                    Text("Kestrel on GitHub")
                }
                .buttonStyle(.kestrelDark)
                .accessibilityHint("Opens github.com in Safari")
                Button("Close", action: close)
                    .font(.kestrelLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
            }
        }
        .multilineTextAlignment(.center)
    }

    // Traces the monogram like aatish.io's intro, with a haptic tap each time the outline passes another eighth.
    private func playTrace() async {
        guard !reduceMotion else {
            withAnimation(.easeOut(duration: Self.fillDuration)) {
                trace = 1
                isFilled = true
            }
            return
        }
        try? await Task.sleep(for: .milliseconds(150))
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: Self.traceDuration)) {
            trace = 1
        }
        var elapsed = 0.0
        for step in 1...PullReveal.hapticSteps {
            let time = Self.traceCurve.inverse.value(at: Double(step) / Double(PullReveal.hapticSteps)) * Self.traceDuration
            try? await Task.sleep(for: .seconds(max(time - elapsed, 0)))
            guard !Task.isCancelled else { return }
            elapsed = time
            traceStep = step
        }
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: Self.fillDuration)) {
            isFilled = true
        }
    }
}

#Preview {
    @Previewable @State var isPresented = true
    Button("Developer") { showDeveloperCard($isPresented) }
        .developerCard(isPresented: $isPresented)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.background)
        .preferredColorScheme(.dark)
}
