import CoreGraphics

// Where the boxes of layout A go, from the design's mockup: two bento columns for the speed over the stat
// row, one for gear or the turn card over the fuel.
struct RideDashboardLayout: Equatable {
    static let sidePadding: CGFloat = 16
    static let topPadding: CGFloat = 10
    static let minimumBottomPadding: CGFloat = 12
    static let headerHeight: CGFloat = 30
    static let headerGap: CGFloat = 10
    static let statHeight: CGFloat = 84
    static let topBoxShare: CGFloat = 0.56
    static let chipRadius: CGFloat = 20
    static let turnGlowOpacity = 0.3

    let gridWidth: CGFloat
    let height: CGFloat

    // The size is the area inside the safe area; bottomInset is the part of the screen below it.
    init(safeSize: CGSize, bottomInset: CGFloat) {
        gridWidth = max(safeSize.width - Self.sidePadding * 2, 0)
        height = max(safeSize.height - Self.topPadding - Self.bottomPadding(bottomInset: bottomInset), 0)
    }

    static func bottomPadding(bottomInset: CGFloat) -> CGFloat {
        max(minimumBottomPadding - bottomInset, 0)
    }

    var grid: BentoGrid {
        BentoGrid(width: gridWidth)
    }

    var boxesHeight: CGFloat {
        max(height - Self.headerHeight - Self.headerGap, 0)
    }

    var speedHeight: CGFloat {
        max(boxesHeight - Self.statHeight - BentoGrid.spacing, 0)
    }

    var topBoxHeight: CGFloat {
        (max(boxesHeight - BentoGrid.spacing, 0) * Self.topBoxShare).rounded()
    }

    var fuelHeight: CGFloat {
        max(boxesHeight - BentoGrid.spacing - topBoxHeight, 0)
    }
}
