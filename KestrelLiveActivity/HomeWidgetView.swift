import AppIntents
import RideActivity
import SwiftUI
import WidgetKit

struct HomeWidgetView: View {
    let entry: HomeWidgetEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var palette: WidgetPalette {
        WidgetPalette(style: entry.style, isFullColor: renderingMode == .fullColor)
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium: MediumHomeWidget(content: entry.content)
            case .systemLarge: LargeHomeWidget(content: entry.content, map: entry.map)
            default: SmallHomeWidget(content: entry.content)
            }
        }
        .foregroundStyle(Color.bone)
        .environment(\.widgetPalette, palette)
        .containerBackground(for: .widget) {
            HomeWidgetBackground(style: entry.style, glow: family == .systemMedium ? .bottomLeading : .bottom)
        }
    }
}

// The colours that differ between the two styles. Outside full colour the system keeps only a colour's opacity, so
// solid fills would become solid blocks; the translucent ones are used there for both styles.
struct WidgetPalette {
    let style: WidgetStyle
    let isFullColor: Bool

    var chip: Color {
        isFullColor && style == .redGlow ? .boxRaised : .chipOnSlate
    }

    var secondary: Color {
        style == .slate ? .boneSecondaryOnSlate : .boneSecondary
    }
}

extension EnvironmentValues {
    @Entry var widgetPalette = WidgetPalette(style: .redGlow, isFullColor: true)
}

private struct HomeWidgetBackground: View {
    static let glowOpacity = 0.32
    static let glowRadius: CGFloat = 240

    let style: WidgetStyle
    let glow: UnitPoint

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        switch style {
        case .redGlow:
            Color.box.overlay {
                RadialGradient(
                    colors: [Color.kestrelRed.opacity(reduceTransparency ? Self.glowOpacity / 2 : Self.glowOpacity), .clear],
                    center: glow,
                    startRadius: 0,
                    endRadius: Self.glowRadius
                )
            }
        case .slate:
            EllipticalGradient(
                stops: [
                    .init(color: .slateTop, location: 0),
                    .init(color: .slateMid, location: 0.6),
                    .init(color: .slateBottom, location: 1)
                ],
                center: UnitPoint(x: 0.3, y: 0),
                startRadiusFraction: 0,
                endRadiusFraction: 1.2
            )
        }
    }
}

private struct SmallHomeWidget: View {
    let content: WidgetContent

    var body: some View {
        // The place drops to one line where two do not fit: the smallest iPhone, or large text.
        ViewThatFits(in: .vertical) {
            layout(placeLines: 2)
            layout(placeLines: 1)
        }
    }

    private func layout(placeLines: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PlaceBlock(content: content, font: .kestrelSecondaryLabel, lines: placeLines)
            Spacer(minLength: 8)
            FuelRow(content: content)
            HStack(spacing: 8) {
                SortieButton(content: content, shape: .capsule(height: WidgetTokens.capsuleHeight), isShort: true)
                DirectionsButton(content: content, shape: .round(size: WidgetTokens.capsuleHeight))
            }
            .padding(.top, 8)
        }
    }
}

private struct MediumHomeWidget: View {
    static let buttonWidth: CGFloat = 112

    let content: WidgetContent

    @Environment(\.widgetPalette) private var palette

    var body: some View {
        HStack(spacing: 14) {
            ViewThatFits(in: .vertical) {
                details(placeLines: 2)
                details(placeLines: 1)
            }
            VStack(spacing: 8) {
                SortieButton(content: content, shape: .tall)
                DirectionsButton(content: content, shape: .tall)
            }
            .frame(width: Self.buttonWidth)
        }
    }

    private func details(placeLines: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PlaceBlock(content: content, font: .callout, lines: placeLines)
            Spacer(minLength: 8)
            FuelRow(content: content)
            caption
                .font(.kestrelCaption)
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
                .padding(.top, 6)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // The odometer goes first when the line is too long.
    private var caption: some View {
        ViewThatFits(in: .horizontal) {
            if content.odometerKm != nil {
                Text("\(content.fuelCaption) · \(content.odometer()) km")
            }
            Text(content.fuelCaption)
                .minimumScaleFactor(0.8)
        }
    }
}

private struct LargeHomeWidget: View {
    let content: WidgetContent
    let map: UIImage?

    @Environment(\.widgetPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            mapBox
            PlaceBlock(content: content, font: .callout, lines: 1)
            HStack(spacing: 10) {
                WidgetChip {
                    VStack(alignment: .leading, spacing: 6) {
                        FuelRow(content: content, unlit: .boneTertiary)
                        Text(content.fuelCaption)
                            .font(.kestrelCaption)
                            .foregroundStyle(palette.secondary)
                    }
                }
                .accessibilityHidden(true)
                WidgetChip {
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetNumber(value: content.odometer(), unit: content.odometerKm == nil ? nil : "km")
                        Text("Odometer")
                            .font(.kestrelCaption)
                            .foregroundStyle(palette.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .fixedSize(horizontal: false, vertical: true)
            WidgetChip {
                HStack(alignment: .firstTextBaseline) {
                    Text("This week")
                        .font(.kestrelCaption)
                        .foregroundStyle(palette.secondary)
                    Spacer(minLength: 8)
                    WidgetNumber(value: content.weekDistance(), unit: content.weekDetail)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                SortieButton(content: content, shape: .capsule(height: WidgetTokens.largeCapsuleHeight))
                DirectionsButton(content: content, shape: .capsule(height: WidgetTokens.largeCapsuleHeight))
            }
        }
    }

    private var mapBox: some View {
        let shape = RoundedRectangle(cornerRadius: WidgetTokens.mapRadius, style: .continuous)
        return Group {
            if let map, content.canWalkToBike {
                Color.clear
                    .frame(height: ParkedMap.height)
                    .overlay {
                        Image(uiImage: map)
                            .resizable()
                            .widgetAccentedRenderingMode(.desaturated)
                            .scaledToFill()
                    }
                    .overlay {
                        ParkedMarker()
                    }
            } else {
                Text(content.mapNote ?? "No map yet.")
                    .font(.kestrelCaption)
                    .foregroundStyle(palette.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: ParkedMap.height)
                    .background(palette.chip)
            }
        }
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}

private struct ParkedMarker: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.bone)
            // Outside full colour both would get the same colour, so the symbol is cut out of the circle.
            Image(systemName: "motorcycle")
                .font(.kestrelCaption.weight(.semibold))
                .foregroundStyle(Color.ink)
                .blendMode(renderingMode == .fullColor ? .normal : .destinationOut)
        }
        .compositingGroup()
        .frame(width: 28, height: 28)
        .dynamicTypeSize(.large)
    }
}

private struct PlaceBlock: View {
    let content: WidgetContent
    let font: Font
    let lines: Int

    @Environment(\.widgetPalette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: "motorcycle")
                Text(content.lead)
            }
            .font(.kestrelMeta.weight(.semibold))
            .foregroundStyle(palette.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Text(content.place)
                .font(font.weight(.semibold))
                .lineLimit(lines)
                .multilineTextAlignment(.leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.spokenSummary)
    }
}

private struct FuelRow: View {
    let content: WidgetContent
    var unlit: Color?

    @Environment(\.widgetPalette) private var palette

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "fuelpump")
                .font(.kestrelCaption)
            WidgetFuelGauge(bars: content.fuelBars, unlit: AnyShapeStyle(unlit ?? palette.chip), lit: AnyShapeStyle(Color.bone))
        }
        .accessibilityHidden(true)
    }
}

private struct WidgetNumber: View {
    let value: String
    let unit: String?

    @Environment(\.widgetPalette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(.kestrelTileNumber(size: 18))
            if let unit {
                Text(unit)
                    .font(.kestrelMeta)
                    .foregroundStyle(palette.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

private struct WidgetChip<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.widgetPalette) private var palette

    var body: some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(palette.chip, in: RoundedRectangle(cornerRadius: WidgetTokens.tallButtonRadius, style: .continuous))
    }
}

private enum WidgetButtonShape {
    case capsule(height: CGFloat)
    case round(size: CGFloat)
    case tall
}

// Fixed in size: these are tap targets, so their text does not grow with Dynamic Type.
private struct WidgetButtonLabel<Icon: View>: View {
    let title: String
    let shape: WidgetButtonShape
    @ViewBuilder let icon: Icon

    var body: some View {
        Group {
            switch shape {
            case .capsule(let height):
                HStack(spacing: 6) {
                    icon
                    text
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
            case .round(let size):
                icon
                    .frame(width: size, height: size)
            case .tall:
                VStack(spacing: 4) {
                    icon
                    text
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .font(.kestrelSecondaryLabel.weight(.semibold))
        .dynamicTypeSize(.large)
    }

    private var text: some View {
        Text(title)
            .lineLimit(1)
            .fixedSize()
    }
}

private extension View {
    @ViewBuilder
    func widgetButtonBackground(_ color: Color, shape: WidgetButtonShape) -> some View {
        switch shape {
        case .capsule, .round: background(color, in: Capsule())
        case .tall: background(color, in: RoundedRectangle(cornerRadius: WidgetTokens.tallButtonRadius, style: .continuous))
        }
    }
}

private struct SortieButton: View {
    static let markWidth: CGFloat = 20

    let content: WidgetContent
    let shape: WidgetButtonShape
    var isShort = false

    @Environment(\.widgetPalette) private var palette

    var body: some View {
        Group {
            if content.endsRecording {
                Button(intent: EndRideIntent(.finish)) {
                    label("End") { Image(systemName: "stop.fill") }
                }
                .accessibilityLabel("End sortie")
            } else {
                Button(intent: StartSortieIntent()) {
                    label(isShort ? "Sortie" : "Start sortie") {
                        KestrelMarkSymbol.artwork
                            .resizable()
                            .scaledToFit()
                            .frame(width: Self.markWidth)
                    }
                }
                .accessibilityLabel("Start sortie")
            }
        }
        .buttonStyle(.plain)
    }

    private func label(_ title: String, @ViewBuilder icon: () -> some View) -> some View {
        WidgetButtonLabel(title: title, shape: shape, icon: icon)
            .foregroundStyle(palette.isFullColor ? Color.ink : Color.bone)
            .widgetAccentable(!palette.isFullColor)
            .widgetButtonBackground(palette.isFullColor ? .bone : palette.chip, shape: shape)
    }
}

private struct DirectionsButton: View {
    let content: WidgetContent
    let shape: WidgetButtonShape

    @Environment(\.widgetPalette) private var palette
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(intent: WalkToParkedBikeIntent()) {
            WidgetButtonLabel(title: "Directions", shape: shape) {
                Image(systemName: "figure.walk")
            }
            .widgetButtonBackground(palette.chip, shape: shape)
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!content.canWalkToBike)
        .opacity(content.canWalkToBike ? 1 : contrast == .increased ? 0.5 : 0.35)
        .accessibilityLabel("Walking directions to your bike")
        .accessibilityValue(content.isRecording ? "Unavailable while riding" : "")
    }
}

// The plain style fades a disabled button by itself, on top of the opacity the design sets.
struct UndimmedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
