import NavKit

enum GuidanceArrowSymbol {
    static let roundabout = "arrow.trianglehead.clockwise"

    static func name(for arrow: GuidanceArrow, isRoundabout: Bool = false) -> String {
        if isRoundabout, arrow != .arrive {
            return roundabout
        }
        return switch arrow {
        case .straight: "arrow.up"
        case .slightRight: "arrow.up.right"
        case .right: "arrow.turn.up.right"
        case .sharpRight: "arrow.down.right"
        case .slightLeft: "arrow.up.left"
        case .left: "arrow.turn.up.left"
        case .sharpLeft: "arrow.down.left"
        case .uTurn: "arrow.uturn.left"
        case .arrive: "flag.checkered"
        }
    }
}

extension Maneuver {
    var symbolName: String {
        GuidanceArrowSymbol.name(for: arrow, isRoundabout: isRoundabout)
    }
}
