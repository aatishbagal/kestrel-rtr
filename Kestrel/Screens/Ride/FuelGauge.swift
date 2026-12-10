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
            return "Read at start"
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
            return "\(bars), read when the bike connected"
        case .lastKnown:
            guard let readAt else { return bars }
            return "\(bars), as of \(Self.ago(readAt, now: now, width: .wide))"
        }
    }

    private static func ago(_ date: Date, now: Date, width: Duration.UnitsFormatStyle.UnitWidth) -> String {
        BikeConnectionText.agoText(date, now: now, width: width).map { "\($0) ago" } ?? "just now"
    }
}

struct FuelGauge: View {
    enum Size {
        case compact
        case regular
    }

    static let largestTextSize = DynamicTypeSize.xxxLarge

    let reading: FuelReading
    var size: Size = .regular
    var now: Date = .now

    var body: some View {
        FuelGaugeContent(reading: reading, size: size, now: now)
            .dynamicTypeSize(...Self.largestTextSize)
    }
}

// Separate from FuelGauge so its scaled sizes read the capped text size.
private struct FuelGaugeContent: View {
    let reading: FuelReading
    let size: FuelGauge.Size
    let now: Date

    @ScaledMetric(relativeTo: .caption) private var compactRowHeight: CGFloat = 8
    @ScaledMetric(relativeTo: .caption) private var regularRowHeight: CGFloat = 12
    @ScaledMetric(relativeTo: .caption) private var gap: CGFloat = 3

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var rowHeight: CGFloat {
        size == .compact ? compactRowHeight : regularRowHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .fuelRowCenter, spacing: gap * 2) {
                    pump
                    scale(minimumWidth: rowHeight * CGFloat(BikeTelemetry.fuelBarCount))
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
            .font(.kestrelCaption)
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
            .font(.kestrelCaption)
            .foregroundStyle(Color.boneTertiary)
        }
    }

    private var segments: some View {
        let lit = reading.litCount ?? 0
        let all = FuelSegments(count: BikeTelemetry.fuelBarCount, gap: gap)
        return ZStack {
            all.fill(Color.boxRaised)
            all.fill(lit == 1 ? Color.kestrelRed : Color.bone)
                .mask(alignment: .leading) {
                    GeometryReader { proxy in
                        Rectangle()
                            .frame(width: proxy.size.width * CGFloat(lit) / CGFloat(BikeTelemetry.fuelBarCount))
                    }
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
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if reading.litCount == nil {
            Text("—")
                .font(.kestrelCaption)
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

private nonisolated struct FuelSegments: Shape {
    let count: Int
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        let width = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
        var path = Path()
        for index in 0..<count {
            path.addRect(CGRect(x: rect.minX + CGFloat(index) * (width + gap), y: rect.minY, width: width, height: rect.height))
        }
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
            FuelGauge(reading: FuelReading(bars: 5, readAt: now.addingTimeInterval(-7_200), source: .lastKnown), size: .compact, now: now)
            FuelGauge(reading: FuelReading(bars: 3, readAt: now.addingTimeInterval(-20), source: .lastKnown), size: .compact, now: now)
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
        FuelGauge(reading: FuelReading(bars: 1, readAt: .now.addingTimeInterval(-3_600), source: .lastKnown), size: .compact)
        FuelGauge(reading: FuelReading(bars: nil, readAt: nil, source: .live), size: .compact)
    }
    .frame(width: 110)
    .kestrelBox()
    .padding(16)
    .background(Color.background)
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
