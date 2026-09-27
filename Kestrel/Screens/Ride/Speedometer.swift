import SwiftUI

struct Speedometer: View {
    let speedKmh: Int?

    static let maxSpeedKmh = 140.0

    private static let sweep = 0.75
    private static let startAngle = Angle.degrees(135)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double {
        min(Double(speedKmh ?? 0) / Self.maxSpeedKmh, 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let diameter = min(proxy.size.width, proxy.size.height * 1.12)
            let lineWidth = diameter * 0.045
            let inset = lineWidth * 0.95

            ZStack {
                arc(to: 1, inset: inset)
                    .stroke(Color.boxRaised, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                arc(to: fraction, inset: inset)
                    .stroke(Color.bone, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                ticks(radius: diameter / 2 - inset, lineWidth: lineWidth)
                marker(radius: diameter / 2 - inset, size: inset * 2)
                readout(diameter: diameter)
            }
            .frame(width: diameter, height: diameter)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: fraction)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed")
        .accessibilityValue(speedKmh.map { "\($0) kilometres per hour" } ?? "Unavailable")
    }

    private func arc(to value: Double, inset: CGFloat) -> some Shape {
        Circle()
            .inset(by: inset)
            .trim(from: 0, to: Self.sweep * value)
            .rotation(Self.startAngle)
    }

    private func ticks(radius: CGFloat, lineWidth: CGFloat) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = radius - lineWidth * 1.3
            for kmh in stride(from: 0, through: Int(Self.maxSpeedKmh), by: 10) {
                let isMajor = kmh % 20 == 0
                let angle = Self.startAngle.radians + Double(kmh) / Self.maxSpeedKmh * Self.sweep * 2 * .pi
                let direction = CGPoint(x: cos(angle), y: sin(angle))
                let inner = outer - (isMajor ? lineWidth * 1.1 : lineWidth * 0.6)
                var tick = Path()
                tick.move(to: CGPoint(x: center.x + direction.x * inner, y: center.y + direction.y * inner))
                tick.addLine(to: CGPoint(x: center.x + direction.x * outer, y: center.y + direction.y * outer))
                context.stroke(tick, with: .color(isMajor ? Color.boneSecondary : Color.boneTertiary), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                if isMajor {
                    let labelRadius = inner - lineWidth * 1.1
                    let label = Text("\(kmh)").font(.kestrelCaption).foregroundStyle(Color.boneTertiary)
                    context.draw(label, at: CGPoint(x: center.x + direction.x * labelRadius, y: center.y + direction.y * labelRadius))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func marker(radius: CGFloat, size: CGFloat) -> some View {
        Circle()
            .fill(Color.bone)
            .frame(width: size, height: size)
            .offset(x: radius)
            .rotationEffect(Self.startAngle + .degrees(360 * Self.sweep * fraction))
            .opacity(speedKmh == nil ? 0 : 1)
    }

    private func readout(diameter: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(speedKmh.map(String.init) ?? "—")
                .font(.kestrelHeroNumber)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(speedKmh ?? 0)))
                .animation(.snappy, value: speedKmh)
            Text("km/h")
                .font(.kestrelMeta)
                .foregroundStyle(Color.boneSecondary)
        }
        .frame(width: diameter * 0.58)
        .offset(y: diameter * 0.04)
    }
}

#Preview {
    VStack(spacing: 12) {
        Speedometer(speedKmh: 74)
            .frame(height: 320)
            .kestrelBox(glow: .top)
        Speedometer(speedKmh: nil)
            .frame(height: 200)
            .kestrelBox()
    }
    .padding(16)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
