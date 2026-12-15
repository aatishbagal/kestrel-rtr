import RideActivity
import SwiftUI

// The next turn on the landscape dashboard. ManeuverBanner is a glass strip made for the map, so this box
// shares its wording and symbols but not its layout.
struct RideTurnCard: View {
    let turn: RideDashboardContent.Turn
    let gridWidth: CGFloat
    let animatesValues: Bool

    var body: some View {
        content
            // The largest size at which a two-line street still fits the smallest iPhone.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .kestrelBox(glow: hasGlow ? .top : nil, glowOpacity: RideDashboardLayout.turnGlowOpacity)
    }

    private var hasGlow: Bool {
        if case .status = turn { false } else { true }
    }

    @ViewBuilder
    private var content: some View {
        switch turn {
        case .maneuver(let symbol, let value, let unit, let street, let arrival, let spoken):
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 14) {
                    arrow(symbol)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(value)
                            .font(.kestrelBoxNumber(size: 44))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .contentTransition(animatesValues ? .numericText() : .identity)
                            .animation(animatesValues ? .smooth : nil, value: value)
                        Text(unit)
                            .font(.kestrelLabel)
                            .foregroundStyle(Color.boneSecondary)
                    }
                }
                .frame(maxHeight: .infinity)
                Text(street)
                    .font(.kestrelLabelEmphasized)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                arrivalLine(arrival)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
        case .status(let title, let arrival):
            VStack(alignment: .leading, spacing: 10) {
                Text("Navigation")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                Text(title)
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .minimumScaleFactor(0.7)
                if let arrival {
                    arrivalLine(arrival)
                }
            }
            .accessibilityElement(children: .combine)
        case .arrived:
            VStack(alignment: .leading, spacing: 8) {
                arrow(RideActivityArrow.arrive.symbolName)
                    .frame(maxHeight: .infinity)
                Text("Arrived")
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Arrived")
        }
    }

    // The token's size, or smaller when a two-line street needs the room.
    private func arrow(_ symbol: String) -> some View {
        let size = LandscapeTokens.rideTurnArrow.value(gridWidth: gridWidth)
        return Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .frame(maxWidth: size, maxHeight: size)
    }

    private func arrivalLine(_ text: String) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}
