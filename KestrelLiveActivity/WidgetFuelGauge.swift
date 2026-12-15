import RideActivity
import SwiftUI
import WidgetKit

// The fuel gauge's eight slanted segments at widget size, without its scale and caption.
struct WidgetFuelGauge: View {
    let bars: Int?
    let unlit: AnyShapeStyle
    let lit: AnyShapeStyle
    var gap: CGFloat = 3
    var height: CGFloat = 10

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let litCount = bars ?? 0
        ZStack {
            FuelSegments(range: litCount..<WidgetSnapshot.fuelBarCount, gap: gap)
                .fill(unlit)
            FuelSegments(range: 0..<litCount, gap: gap)
                .fill(litCount == 1 && renderingMode == .fullColor ? AnyShapeStyle(Color.kestrelRed) : lit)
                .widgetAccentable()
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// Leans at the tachometer's 14 degrees, like the app's gauge.
private struct FuelSegments: Shape {
    static let slantAngle = Angle.degrees(14)

    let range: Range<Int>
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        let count = CGFloat(WidgetSnapshot.fuelBarCount)
        let slant = rect.height * tan(Self.slantAngle.radians)
        let width = (rect.width - slant - gap * (count - 1)) / count
        var path = Path()
        for index in range {
            let x = rect.minX + CGFloat(index) * (width + gap)
            path.addLines([
                CGPoint(x: x, y: rect.maxY),
                CGPoint(x: x + slant, y: rect.minY),
                CGPoint(x: x + slant + width, y: rect.minY),
                CGPoint(x: x + width, y: rect.maxY)
            ])
            path.closeSubpath()
        }
        return path
    }
}
