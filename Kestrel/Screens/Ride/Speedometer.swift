import SwiftUI

// The ride gauges come in the size used on the portrait screens and in the landscape dashboard's larger one.
nonisolated enum RideGaugeSize: Equatable {
    case standard
    case landscape(gridWidth: CGFloat)

    var isLandscape: Bool {
        self != .standard
    }
}

struct Speedometer: View {
    let speedKmh: Int?
    let rpm: Int?
    var isCompact = false

    static let maxSpeedKmh = 140.0

    static func glowIntensity(speedKmh: Int?) -> Double {
        0.3 + 1.3 * min(Double(speedKmh ?? 0) / maxSpeedKmh, 1)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 12 : 24) {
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
                .frame(height: isCompact ? 52 : 72)
                .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: rpm)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
    }
}

struct Tachometer: View {
    let rpm: Int
    var size = RideGaugeSize.standard
    var showsLabels = true

    static let maxRPM = 12_000
    private static let stepRPM = 500
    private static let labelStepRPM = 2_000
    private static let redlineRPM = 9_000

    // The landscape gauge's full height, bars and labels.
    static func landscapeHeight(gridWidth: CGFloat, showsLabels: Bool) -> CGFloat {
        let gauge = Tachometer(rpm: 0, size: .landscape(gridWidth: gridWidth), showsLabels: showsLabels)
        return LandscapeTokens.tachometerBarHeight + gauge.labelHeight + gauge.spacing
    }

    private var labelHeight: CGFloat {
        guard showsLabels else { return 0 }
        return switch size {
        case .standard: 18
        case .landscape(let gridWidth): (LandscapeTokens.tachometerLabel.value(gridWidth: gridWidth) * 1.3).rounded()
        }
    }

    private var spacing: CGFloat {
        guard showsLabels else { return 0 }
        return size.isLandscape ? 2 : 8
    }

    private var labelFont: Font {
        switch size {
        case .standard: .kestrelCaption
        case .landscape(let gridWidth): .system(size: LandscapeTokens.tachometerLabel.value(gridWidth: gridWidth))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let barsHeight = proxy.size.height - labelHeight - spacing
            let count = Self.maxRPM / Self.stepRPM + 1
            let firstRedBar = Self.redlineRPM / Self.stepRPM
            let bars = SlantedBars(count: count, height: barsHeight)
            let normalBars = SlantedBars(count: count, height: barsHeight, range: 0..<firstRedBar)
            let redBars = SlantedBars(count: count, height: barsHeight, range: firstRedBar..<count)
            let redStart = bars.bottomCenterX(ofBar: firstRedBar, width: proxy.size.width) / proxy.size.width
            let fraction = min(Double(rpm) / Double(Self.maxRPM), 1)

            VStack(alignment: .leading, spacing: spacing) {
                ZStack {
                    bars.fill(Color.boxRaised)
                    redBars.fill(redFade(from: redStart, opacities: 0.15...0.4))
                    ZStack {
                        normalBars.fill(Color.bone)
                        redBars.fill(redFade(from: redStart, opacities: 0.75...1))
                    }
                    .mask {
                        SlantedFill(fraction: fraction, slant: bars.slant)
                    }
                }
                .frame(height: barsHeight)

                Canvas { context, size in
                    for value in stride(from: 0, through: Self.maxRPM, by: Self.labelStepRPM) {
                        let x = bars.bottomCenterX(ofBar: value / Self.stepRPM, width: size.width)
                        let label = context.resolve(Text("\(value / 1000)").font(labelFont).foregroundStyle(Color.boneTertiary))
                        let halfWidth = label.measure(in: size).width / 2
                        context.draw(label, at: CGPoint(x: min(max(x, halfWidth), size.width - halfWidth), y: size.height / 2))
                    }
                }
                .frame(height: labelHeight)
                .opacity(showsLabels ? 1 : 0)
            }
        }
    }

    private func redFade(from start: Double, opacities: ClosedRange<Double>) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color.kestrelRed.opacity(opacities.lowerBound), location: start),
                .init(color: Color.kestrelRed.opacity(opacities.upperBound), location: 1),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

nonisolated struct SlantedBars: Shape {
    let count: Int
    let height: CGFloat
    var range: Range<Int>?

    private static let gapRatio = 0.9
    static let slantAngle = Angle.degrees(14)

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
        for index in range ?? 0..<count {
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
