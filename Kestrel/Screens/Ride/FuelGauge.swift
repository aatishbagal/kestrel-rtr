import BikeKit
import SwiftUI

// What the gauge shows: the bars the bike sent, when they were read, and whether they come from the
// current connection or from the last values stored on this phone.
nonisolated struct FuelReading: Equatable {
    enum Source: Equatable {
        case live
        case lastKnown
    }

    var bars: Int?
    var readAt: Date?
    var source: Source

    var litCount: Int? {
        bars.flatMap { BikeTelemetry.fuelBarRange.contains($0) ? $0 : nil }
    }

    func caption(now: Date) -> String? {
        guard litCount != nil else { return nil }
        switch source {
        case .live:
            guard let readAt else { return nil }
            return "Updated \(Self.updated(readAt, now: now))"
        case .lastKnown:
            guard let readAt else { return nil }
            return "As of \(Self.ago(readAt, now: now, width: .abbreviated))"
        }
    }

    func spoken(now: Date) -> String {
        guard let litCount else { return "Fuel, not available" }
        let bars = "Fuel, \(litCount) of \(BikeTelemetry.fuelBarCount) bars"
        switch source {
        case .live:
            guard let readAt else { return bars }
            return "\(bars), updated \(Self.updated(readAt, now: now, spoken: true))"
        case .lastKnown:
            guard let readAt else { return bars }
            return "\(bars), as of \(Self.ago(readAt, now: now, width: .wide))"
        }
    }

    // The bike resends the bars whenever they change, so the caption says when it last sent them: "just now"
    // within the first minute (Home's relative wording), then the time, such as "19:56".
    static func updated(_ readAt: Date, now: Date, spoken: Bool = false) -> String {
        guard BikeConnectionText.agoText(readAt, now: now) != nil else { return "just now" }
        let time = readAt.formatted(date: .omitted, time: .shortened)
        return spoken ? "at \(time)" : time
    }

    private static func ago(_ date: Date, now: Date, width: Duration.UnitsFormatStyle.UnitWidth) -> String {
        BikeConnectionText.agoText(date, now: now, width: width).map { "\($0) ago" } ?? "just now"
    }
}

struct FuelGauge: View {
    static let largestTextSize = DynamicTypeSize.xxxLarge

    let reading: FuelReading
    var now: Date = .now
    var size = RideGaugeSize.standard

    var body: some View {
        FuelGaugeContent(reading: reading, now: now, size: size)
            .dynamicTypeSize(...Self.largestTextSize)
    }
}

// Separate from FuelGauge so its scaled sizes read the capped text size.
private struct FuelGaugeContent: View {
    let reading: FuelReading
    let now: Date
    let size: RideGaugeSize

    @ScaledMetric(relativeTo: .caption) private var standardRowHeight: CGFloat = 15
    @ScaledMetric(relativeTo: .caption) private var gap: CGFloat = 3

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rowHeight: CGFloat {
        size.isLandscape ? LandscapeTokens.fuelGaugeSegmentHeight : standardRowHeight
    }

    private var font: Font {
        size.isLandscape ? .kestrelSecondaryLabel : .kestrelCaption
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .fuelRowCenter, spacing: gap * 2) {
                    pump
                    scale(minimumWidth: size.isLandscape ? 0 : rowHeight * CGFloat(BikeTelemetry.fuelBarCount))
                }
                VStack(alignment: .leading, spacing: 4) {
                    pump
                    scale(minimumWidth: 0)
                }
            }
            caption
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reading.spoken(now: now))
    }

    private var pump: some View {
        Image(systemName: "fuelpump")
            .font(font)
            .foregroundStyle(Color.bone)
    }

    private func scale(minimumWidth: CGFloat) -> some View {
        VStack(spacing: 2) {
            segments
                .frame(minWidth: minimumWidth)
                .frame(height: rowHeight)
                .alignmentGuide(.fuelRowCenter) { $0[VerticalAlignment.center] }
            ZStack {
                HStack {
                    Text("E")
                    Spacer(minLength: gap)
                    Text("F")
                }
                Rectangle()
                    .fill(Color.boneTertiary)
                    .frame(width: gap / 2, height: rowHeight / 2)
            }
            .font(font)
            .foregroundStyle(Color.boneTertiary)
        }
    }

    private var segments: some View {
        let lit = reading.litCount ?? 0
        let all = FuelSegments(count: BikeTelemetry.fuelBarCount, gap: gap)
        return ZStack {
            all.fill(Color.boxRaised)
            all.fill(lit == 1 ? Color.kestrelRed : Color.bone)
                .mask {
                    FuelSegmentsFill(segments: all, lit: lit)
                }
                .id(lit)
                .transition(.opacity)
        }
        .animation(reduceMotion ? nil : .smooth, value: lit)
    }

    @ViewBuilder
    private var caption: some View {
        if let text = reading.caption(now: now) {
            Text(text)
                .font(font)
                .foregroundStyle(Color.boneSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if reading.litCount == nil {
            Text("—")
                .font(font)
                .foregroundStyle(Color.bone)
        }
    }
}

private extension VerticalAlignment {
    enum FuelRowCenter: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions[VerticalAlignment.center]
        }
    }

    static let fuelRowCenter = VerticalAlignment(FuelRowCenter.self)
}

// Segments lean at the tachometer's angle, so the row is one slant wider than its segments and gaps.
private nonisolated struct FuelSegments: Shape {
    let count: Int
    let gap: CGFloat

    func slant(height: CGFloat) -> CGFloat {
        height * tan(SlantedBars.slantAngle.radians)
    }

    func segmentWidth(in rect: CGRect) -> CGFloat {
        (rect.width - slant(height: rect.height) - gap * CGFloat(count - 1)) / CGFloat(count)
    }

    func path(in rect: CGRect) -> Path {
        let slant = slant(height: rect.height)
        let width = segmentWidth(in: rect)
        var path = Path()
        for index in 0..<count {
            let x = rect.minX + CGFloat(index) * (width + gap)
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + slant, y: rect.minY))
            path.addLine(to: CGPoint(x: x + slant + width, y: rect.minY))
            path.addLine(to: CGPoint(x: x + width, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

// Covers the first lit segments, cutting through the middle of the next gap along the same slant.
private nonisolated struct FuelSegmentsFill: Shape {
    let segments: FuelSegments
    let lit: Int

    func path(in rect: CGRect) -> Path {
        let slant = segments.slant(height: rect.height)
        let edge = rect.minX + CGFloat(lit) * (segments.segmentWidth(in: rect) + segments.gap) - segments.gap / 2
        var path = Path()
        guard lit > 0 else { return path }
        path.move(to: CGPoint(x: rect.minX - slant, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX - slant, y: rect.minY))
        path.addLine(to: CGPoint(x: edge + slant, y: rect.minY))
        path.addLine(to: CGPoint(x: edge, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#Preview("States") {
    let now = Date.now
    ScrollView {
        VStack(alignment: .leading, spacing: 20) {
            ForEach([8, 7, 4, 2, 1], id: \.self) { bars in
                FuelGauge(reading: FuelReading(bars: bars, readAt: now, source: .live), now: now)
            }
            FuelGauge(reading: FuelReading(bars: nil, readAt: nil, source: .live), now: now)
            FuelGauge(reading: FuelReading(bars: 0, readAt: now, source: .live), now: now)
            FuelGauge(reading: FuelReading(bars: 9, readAt: now, source: .live), now: now)
            FuelGauge(reading: FuelReading(bars: 5, readAt: now.addingTimeInterval(-7_200), source: .lastKnown), now: now)
            FuelGauge(reading: FuelReading(bars: 3, readAt: now.addingTimeInterval(-20), source: .lastKnown), now: now)
        }
        .kestrelBox()
        .padding(16)
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}

#Preview("Largest text") {
    VStack(alignment: .leading, spacing: 20) {
        FuelGauge(reading: FuelReading(bars: 6, readAt: .now, source: .live))
        FuelGauge(reading: FuelReading(bars: 1, readAt: .now.addingTimeInterval(-3_600), source: .lastKnown))
        FuelGauge(reading: FuelReading(bars: nil, readAt: nil, source: .live))
    }
    .frame(width: 110)
    .kestrelBox()
    .padding(16)
    .background(Color.background)
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
