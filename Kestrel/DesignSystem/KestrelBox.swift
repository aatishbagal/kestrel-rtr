import RideActivity
import SwiftUI

enum KestrelRadius {
    static let box: CGFloat = 28
    static let listRow: CGFloat = 22
    static let tile: CGFloat = 18
}

// The home screen widget's own sizes, with the values of DESIGN.md 12.
enum WidgetTokens {
    static let capsuleHeight: CGFloat = 36
    static let largeCapsuleHeight: CGFloat = 40
    static let tallButtonRadius: CGFloat = 16
    static let mapRadius: CGFloat = 14
}

// The Kestrel mark in one colour. Widgets draw the app's own artwork. Controls accept only symbols, so they use the
// custom symbol made from the same shapes.
enum KestrelMarkSymbol {
    static let artwork = Image(.kestrelMark).renderingMode(.template)
    static let symbol = Image("kestrel.mark")
}

extension View {
    // A glowOpacity is used as it is; without one the opacity follows the box's size and glowIntensity.
    func kestrelBox(glow: UnitPoint? = nil, glowIntensity: Double = 1, glowOpacity: Double? = nil, cornerRadius: CGFloat = KestrelRadius.box, padding: CGFloat = 16) -> some View {
        modifier(KestrelBoxModifier(glow: glow, glowIntensity: glowIntensity, fixedGlowOpacity: glowOpacity, cornerRadius: cornerRadius, padding: padding))
    }

    func kestrelLightBox() -> some View {
        let shape = RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous)
        return foregroundStyle(Color.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.bone, in: shape)
            .contentShape(shape)
    }
}

private struct KestrelBoxModifier: ViewModifier {
    let glow: UnitPoint?
    let glowIntensity: Double
    let fixedGlowOpacity: Double?
    let cornerRadius: CGFloat
    let padding: CGFloat

    @Environment(\.themeGlow) private var themeGlow
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Color.bone)
            .background {
                shape.fill(Color.box)
                    .overlay {
                        if let glow {
                            GeometryReader { proxy in
                                BoxGlow(slateAmount: themeGlow.slateAmount, center: glow, opacity: Self.maxGlowOpacity)
                                    .animation(themeGlow.animation, value: themeGlow.slateAmount)
                                    .opacity(glowOpacity(for: proxy.size) / Self.maxGlowOpacity)
                            }
                        }
                    }
                    .clipShape(shape)
            }
    }

    private static let maxGlowOpacity = 0.45

    private func glowOpacity(for size: CGSize) -> Double {
        let largeness = min(max((sqrt(size.width * size.height) - 100) / 220, 0), 1)
        let opacity = min(fixedGlowOpacity ?? (Self.maxGlowOpacity - 0.17 * largeness) * glowIntensity, Self.maxGlowOpacity)
        return reduceTransparency ? opacity * 0.5 : opacity
    }
}

// Works out its colour on every frame of a theme change, so that all glows pass through the same colours.
private struct BoxGlow: View, Animatable {
    var slateAmount: Double
    let center: UnitPoint
    let opacity: Double

    var animatableData: Double {
        get { slateAmount }
        set { slateAmount = newValue }
    }

    var body: some View {
        RadialGradient(
            colors: [Color.kestrelGlow(slateAmount: slateAmount).opacity(opacity), .clear],
            center: center,
            startRadius: 0,
            endRadius: 240
        )
    }
}

extension View {
    func kestrelListRow(top: CGFloat = 5) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 16, bottom: 5, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

struct KestrelLightButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kestrelCapsule(fill: .bone, text: .ink, isPressed: configuration.isPressed)
    }
}

struct KestrelDarkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kestrelCapsule(fill: .box, text: .bone, isPressed: configuration.isPressed)
    }
}

struct KestrelInkButtonStyle: ButtonStyle {
    var isProminent = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kestrelCapsule(
                fill: isProminent ? .ink : .ink.opacity(0.1),
                text: isProminent ? .bone : .ink,
                isPressed: configuration.isPressed
            )
    }
}

struct KestrelLightBoxButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .kestrelLightBox()
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == KestrelLightButtonStyle {
    static var kestrelLight: KestrelLightButtonStyle { KestrelLightButtonStyle() }
}

extension ButtonStyle where Self == KestrelDarkButtonStyle {
    static var kestrelDark: KestrelDarkButtonStyle { KestrelDarkButtonStyle() }
}

extension ButtonStyle where Self == KestrelInkButtonStyle {
    static var kestrelInk: KestrelInkButtonStyle { KestrelInkButtonStyle() }
    static var kestrelInkSubtle: KestrelInkButtonStyle { KestrelInkButtonStyle(isProminent: false) }
}

extension ButtonStyle where Self == KestrelLightBoxButtonStyle {
    static var kestrelLightBox: KestrelLightBoxButtonStyle { KestrelLightBoxButtonStyle() }
}

private extension View {
    func kestrelCapsule(fill: Color, text: Color, isPressed: Bool) -> some View {
        font(.kestrelLabelEmphasized)
            .foregroundStyle(text)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(fill, in: Capsule())
            .contentShape(Capsule())
            .opacity(isPressed ? 0.7 : 1)
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                Text("48")
                    .font(.kestrelHeroNumber)
                Text("km/h")
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            .frame(maxWidth: .infinity)
            .kestrelBox(glow: .top)

            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text("Gear")
                        .font(.kestrelCaption)
                        .foregroundStyle(Color.boneSecondary)
                    Text("3")
                        .font(.kestrelBoxNumber())
                }
                .kestrelBox(glow: .topLeading, cornerRadius: KestrelRadius.tile, padding: 14)

                VStack(alignment: .leading) {
                    Text("RPM")
                        .font(.kestrelCaption)
                        .foregroundStyle(Color.boneSecondary)
                    Text("5200")
                        .font(.kestrelBoxNumber())
                }
                .kestrelBox(cornerRadius: KestrelRadius.tile, padding: 14)
            }

            VStack(alignment: .leading) {
                Text("Sortie · 08:50 AM")
                    .font(.kestrelLabel)
                Text("24 Sep · 10.3 km · 32m 59s")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
            .kestrelBox(glow: .leading, cornerRadius: KestrelRadius.listRow)

            HStack(spacing: 12) {
                Button("Navigate") {}
                    .buttonStyle(.kestrelLight)
                Button("End ride") {}
                    .buttonStyle(.kestrelDark)
            }
        }
        .padding(16)
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}
