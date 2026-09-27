import SwiftUI

struct Speedometer: View {
    let speedKmh: Int?
    let rpm: Int?

    static let maxSpeedKmh = 140.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Speed")
            .accessibilityValue(speedKmh.map { "\($0) kilometres per hour" } ?? "Unavailable")

            Tachometer(rpm: rpm ?? 0)
                .frame(height: 96)
                .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: rpm)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
    }
}

private struct Tachometer: View {
    let rpm: Int

    static let maxRPM = 12_000
    private static let stepRPM = 500
    private static let labelStepRPM = 2_000
    // The exact redline is unknown, so the red fades in across this range.
    private static let redlineFade = 9_000...10_000

    private static let redlineHeight: CGFloat = 3
    private static let labelHeight: CGFloat = 18
    private static let spacing: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let barsHeight = proxy.size.height - Self.redlineHeight - Self.labelHeight - Self.spacing * 2
            let bars = SlantedBars(count: Self.maxRPM / Self.stepRPM + 1, height: barsHeight)
            let fraction = min(Double(rpm) / Double(Self.maxRPM), 1)

            VStack(alignment: .leading, spacing: Self.spacing) {
                ZStack {
                    bars.fill(Color.boxRaised)
                    bars.fill(Color.bone)
                        .mask {
                            SlantedFill(fraction: fraction, slant: bars.slant)
                        }
                }
                .frame(height: barsHeight)

                redline(bars: bars, width: proxy.size.width)

                Canvas { context, size in
                    for value in stride(from: 0, through: Self.maxRPM, by: Self.labelStepRPM) {
                        let x = bars.bottomCenterX(ofBar: value / Self.stepRPM, width: size.width)
                        let label = context.resolve(Text("\(value / 1000)").font(.kestrelCaption).foregroundStyle(Color.boneTertiary))
                        let halfWidth = label.measure(in: size).width / 2
                        context.draw(label, at: CGPoint(x: min(max(x, halfWidth), size.width - halfWidth), y: size.height / 2))
                    }
                }
                .frame(height: Self.labelHeight)
            }
        }
    }

    private func redline(bars: SlantedBars, width: CGFloat) -> some View {
        let start = bars.bottomCenterX(ofBar: Self.redlineFade.lowerBound / Self.stepRPM, width: width)
        let solid = bars.bottomCenterX(ofBar: Self.redlineFade.upperBound / Self.stepRPM, width: width)
        let end = width - bars.slant
        let solidStop = (solid - start) / max(end - start, 1)

        return Capsule()
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.kestrelRed.opacity(0), location: 0),
                        .init(color: Color.kestrelRed, location: solidStop),
                        .init(color: Color.kestrelRed, location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: end - start, height: Self.redlineHeight)
            .offset(x: start)
    }
}

private nonisolated struct SlantedBars: Shape {
    let count: Int
    let height: CGFloat

    private static let gapRatio = 0.6
    private static let slantAngle = Angle.degrees(14)

    var slant: CGFloat {
        height * tan(Self.slantAngle.radians)
    }

    func barWidth(in width: CGFloat) -> CGFloat {
        (width - slant) / (CGFloat(count) + CGFloat(count - 1) * Self.gapRatio)
    }

    func bottomCenterX(ofBar index: Int, width: CGFloat) -> CGFloat {
        let bar = barWidth(in: width)
        return CGFloat(index) * bar * (1 + Self.gapRatio) + bar / 2
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let bar = barWidth(in: rect.width)
        for index in 0..<count {
            let x = rect.minX + CGFloat(index) * bar * (1 + Self.gapRatio)
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + slant, y: rect.minY))
            path.addLine(to: CGPoint(x: x + slant + bar, y: rect.minY))
            path.addLine(to: CGPoint(x: x + bar, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

private nonisolated struct SlantedFill: Shape {
    var fraction: Double
    let slant: CGFloat

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let edge = rect.minX + (rect.width - slant) * fraction
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - slant, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX - slant, y: rect.minY))
        path.addLine(to: CGPoint(x: edge + slant, y: rect.minY))
        path.addLine(to: CGPoint(x: edge, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview {
    VStack(spacing: 12) {
        Speedometer(speedKmh: 74, rpm: 9_600)
            .frame(height: 320)
            .kestrelBox(glow: .bottomLeading)
        Speedometer(speedKmh: nil, rpm: nil)
            .frame(height: 220)
            .kestrelBox()
    }
    .padding(16)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
