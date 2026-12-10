import BikeKit
import BikeProtocol
import SwiftUI

// The riding mode the bike reports in heartbeat 56, drawn the way the cluster shows it: three slanted
// segments in the cluster's order, Rain, Urban and Sport, the active one lit and the others dimmed. Nothing
// is shown while the bike is not live or when the mode is unknown. Read-only: nothing is sent to the bike.
struct RidingModeStrip: View {
    static let largestTextSize = DynamicTypeSize.xxxLarge
    static let order: [RidingMode] = [.rain, .urban, .sport]
    static let inactiveOpacity = 0.3

    let mode: RidingMode?

    var body: some View {
        if let mode, let title = mode.title {
            RidingModeSegments(active: mode)
                .dynamicTypeSize(...Self.largestTextSize)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Riding mode, \(title)")
        }
    }

    // The mode to show: only from a live stream, never from values remembered after a disconnect.
    static func mode(_ status: BikeStatus, connection: BikeConnectionManagerState?) -> RidingMode? {
        guard status.connection == .connected else { return nil }
        switch connection {
        case nil, .demoData, .live: return status.telemetry?.ridingMode
        default: return nil
        }
    }
}

// Separate from RidingModeStrip so its scaled sizes read the capped text size.
private struct RidingModeSegments: View {
    let active: RidingMode

    @ScaledMetric(relativeTo: .caption) private var gap: CGFloat = 3
    @ScaledMetric(relativeTo: .caption) private var horizontalPadding: CGFloat = 12
    @ScaledMetric(relativeTo: .caption) private var verticalPadding: CGFloat = 3

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        EqualWidthRow(spacing: gap) {
            ForEach(RidingModeStrip.order, id: \.raw) { mode in
                segment(mode)
            }
        }
        .animation(reduceMotion ? nil : .smooth, value: active)
    }

    private func segment(_ mode: RidingMode) -> some View {
        Text(mode.title ?? "")
            .font(.kestrelCaption.weight(.semibold))
            .textCase(.uppercase)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color.ink)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity)
            .background {
                ModeSegment().fill(Color.bone)
            }
            .compositingGroup()
            .opacity(mode == active ? 1 : RidingModeStrip.inactiveOpacity)
    }
}

// A segment leaning at the tachometer's angle, centred on its frame so that the gap between two segments
// is the same along the whole slant, as between the fuel bars.
private nonisolated struct ModeSegment: Shape {
    func path(in rect: CGRect) -> Path {
        let half = rect.height * tan(SlantedBars.slantAngle.radians) / 2
        var path = Path()
        path.move(to: CGPoint(x: rect.minX - half, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + half, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX + half, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - half, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// Lays its children out in a row, each as wide as the widest, so the three segments match like the cluster's.
private struct EqualWidthRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let widest = sizes.map(\.width).max() ?? 0
        let height = sizes.map(\.height).max() ?? 0
        let total = widest * CGFloat(subviews.count) + totalSpacing(subviews.count)
        return CGSize(width: min(total, proposal.width ?? total), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let width = (bounds.width - totalSpacing(subviews.count)) / CGFloat(subviews.count)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(index) * (width + spacing), y: bounds.minY),
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
        }
    }

    private func totalSpacing(_ count: Int) -> CGFloat {
        spacing * CGFloat(max(count - 1, 0))
    }
}

#Preview {
    VStack(spacing: 20) {
        RidingModeStrip(mode: .rain)
        RidingModeStrip(mode: .urban)
        RidingModeStrip(mode: .sport)
        RidingModeStrip(mode: .unknown(0x09))
    }
    .frame(maxWidth: .infinity)
    .kestrelBox()
    .padding(16)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
