import NavKit
import RideActivity

enum GuidanceArrowSymbol {
    static let roundabout = RideActivityArrow.roundabout.symbolName

    static func name(for arrow: GuidanceArrow, isRoundabout: Bool = false) -> String {
        RideActivityArrow(arrow, isRoundabout: isRoundabout).symbolName
    }
}

extension RideActivityArrow {
    init(_ arrow: GuidanceArrow, isRoundabout: Bool = false) {
        self = RideActivityArrow(guidanceArrow: arrow.rawValue, isRoundabout: isRoundabout) ?? .straight
    }
}

extension Maneuver {
    var symbolName: String {
        GuidanceArrowSymbol.name(for: arrow, isRoundabout: isRoundabout)
    }
}
