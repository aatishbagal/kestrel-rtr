import SwiftUI

// The landscape ride dashboard's tokens, with the values of DESIGN.md 4, Landscape dashboard.
nonisolated enum LandscapeTokens {
    // A size given for the smallest and the largest iPhone. Phones in between follow the width of the bento
    // grid, so they get the largest layout scaled down.
    struct Size: Equatable {
        static let smallestGridWidth: CGFloat = 635
        static let largestGridWidth: CGFloat = 800

        let smallest: CGFloat
        let largest: CGFloat

        func value(gridWidth: CGFloat) -> CGFloat {
            let position = (gridWidth - Self.smallestGridWidth) / (Self.largestGridWidth - Self.smallestGridWidth)
            return smallest + (largest - smallest) * min(max(position, 0), 1)
        }
    }

    static let rideHero = Size(smallest: 84, largest: 112)
    static let rideHeroThreeDigitStep: CGFloat = 16
    static let rideGear: CGFloat = 120
    static let rideGearChip: CGFloat = 52
    static let rideTurnArrow = Size(smallest: 78, largest: 104)
    static let rideCaptionMinimum: CGFloat = 15
    static let tachometerBarHeight: CGFloat = 26
    static let tachometerLabel = Size(smallest: 13, largest: 15)
    static let fuelGaugeSegmentHeight: CGFloat = 22
    static let modeStripHeight: CGFloat = 24
    static let modeStripText: CGFloat = 13
    static let modeStripMaxWidth: CGFloat = 280
    static let dashboardControlsTimeout: TimeInterval = 5
    static let dashboardDim = 0.55

    static func rideHero(speedKmh: Int?, gridWidth: CGFloat) -> CGFloat {
        rideHero.value(gridWidth: gridWidth) - ((speedKmh ?? 0) >= 100 ? rideHeroThreeDigitStep : 0)
    }
}

extension Font {
    static func kestrelRideHeroLandscape(speedKmh: Int?, gridWidth: CGFloat) -> Font {
        kestrelDisplay(size: LandscapeTokens.rideHero(speedKmh: speedKmh, gridWidth: gridWidth), relativeTo: .largeTitle)
    }

    static var kestrelRideGearLandscape: Font { kestrelDisplay(size: LandscapeTokens.rideGear, relativeTo: .largeTitle) }
    static var kestrelRideGearChipLandscape: Font { kestrelDisplay(size: LandscapeTokens.rideGearChip, relativeTo: .largeTitle) }
}
