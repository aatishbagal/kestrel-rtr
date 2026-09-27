import SwiftUI

struct Speedometer: View {
    let speedKmh: Int?

    static let maxSpeedKmh = 140.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double {
        min(Double(speedKmh ?? 0) / Self.maxSpeedKmh, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(speedKmh.map(String.init) ?? "—")
                    .font(.kestrelHeroNumber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(speedKmh ?? 0)))
                    .animation(.snappy, value: speedKmh)
                Text("km/h")
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }

            SpeedRamp(fraction: fraction)
                .padding(.top, 16)
                .frame(maxHeight: .infinity)
                .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: fraction)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed")
        .accessibilityValue(speedKmh.map { "\($0) kilometres per hour" } ?? "Unavailable")
    }
}

private struct SpeedRamp: View {
    let fraction: Double

    private static let stepKmh = 5
    private static let labelStepKmh = 20
    private static let labelHeight: CGFloat = 18

    var body: some View {
        GeometryReader { proxy in
            let bars = RampBars(count: Int(Speedometer.maxSpeedKmh) / Self.stepKmh + 1)
            let barsHeight = proxy.size.height - Self.labelHeight

            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    bars.fill(Color.boxRaised)
                    bars.fill(Color.bone)
                        .mask(alignment: .leading) {
                            Rectangle()
                                .frame(width: proxy.size.width * fraction)
                        }
                }
                .frame(height: barsHeight)

                Canvas { context, size in
                    for kmh in stride(from: 0, through: Int(Speedometer.maxSpeedKmh), by: Self.labelStepKmh) {
                        let x = bars.centerX(ofBar: kmh / Self.stepKmh, width: size.width)
                        let label = context.resolve(Text("\(kmh)").font(.kestrelCaption).foregroundStyle(Color.boneTertiary))
                        let halfWidth = label.measure(in: size).width / 2
                        let clampedX = min(max(x, halfWidth), size.width - halfWidth)
                        context.draw(label, at: CGPoint(x: clampedX, y: size.height / 2))
                    }
                }
                .frame(height: Self.labelHeight)
            }
        }
        .accessibilityHidden(true)
    }
}

private nonisolated struct RampBars: Shape {
    let count: Int

    private static let gapRatio = 0.55
    private static let minimumHeightRatio = 0.16

    func barWidth(in width: CGFloat) -> CGFloat {
        width / (CGFloat(count) + CGFloat(count - 1) * Self.gapRatio)
    }

    func centerX(ofBar index: Int, width: CGFloat) -> CGFloat {
        let bar = barWidth(in: width)
        return CGFloat(index) * bar * (1 + Self.gapRatio) + bar / 2
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let bar = barWidth(in: rect.width)
        for index in 0..<count {
            let progress = CGFloat(index) / CGFloat(count - 1)
            let height = rect.height * (Self.minimumHeightRatio + (1 - Self.minimumHeightRatio) * progress)
            let frame = CGRect(
                x: rect.minX + CGFloat(index) * bar * (1 + Self.gapRatio),
                y: rect.maxY - height,
                width: bar,
                height: height
            )
            path.addRoundedRect(in: frame, cornerSize: CGSize(width: bar / 2, height: bar / 2), style: .continuous)
        }
        return path
    }
}

#Preview {
    VStack(spacing: 12) {
        Speedometer(speedKmh: 74)
            .frame(height: 320)
            .kestrelBox(glow: .bottomLeading)
        Speedometer(speedKmh: nil)
            .frame(height: 200)
            .kestrelBox()
    }
    .padding(16)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
