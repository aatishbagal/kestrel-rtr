import SwiftUI

// The colour of every themed glow. The colours come from the asset catalog of the app, extension or Watch app
// that draws them.
public struct ThemeGlow: Equatable, Sendable {
    // The one value to change to retune the Slate glow: how far SlateTop is lifted toward Bone, from 0 to 1.
    public static let slateLift = 0.35
    public static let switchDuration: TimeInterval = 1

    // 0 is Red and 1 is Slate. Between the two while the theme is changing.
    public var slateAmount: Double
    // Nil switches at once.
    public var animation: Animation?

    public init(theme: Theme, animation: Animation? = nil) {
        slateAmount = theme == .slate ? 1 : 0
        self.animation = animation
    }
}

public extension Color {
    static func kestrelGlow(_ theme: Theme) -> Color {
        kestrelGlow(slateAmount: ThemeGlow(theme: theme).slateAmount)
    }

    static func kestrelGlow(slateAmount: Double) -> Color {
        let red = Color("KestrelRed", bundle: .main)
        guard slateAmount > 0 else { return red }
        let slate = Color("SlateTop", bundle: .main).mix(with: Color("Bone", bundle: .main), by: ThemeGlow.slateLift, in: .perceptual)
        guard slateAmount < 1 else { return slate }
        return red.mix(with: slate, by: slateAmount, in: .perceptual)
    }
}

public extension EnvironmentValues {
    @Entry var themeGlow = ThemeGlow(theme: .red)
}
