// Mirrors NavKit's GuidanceArrow (same raw values) so the extension does not link NavKit,
// and holds the one arrow-to-symbol mapping used by the navigation banner and the Live Activity.
public enum RideActivityArrow: String, Codable, CaseIterable, Hashable, Sendable {
    case straight
    case slightRight
    case right
    case sharpRight
    case slightLeft
    case left
    case sharpLeft
    case uTurn
    case arrive
    case roundabout

    public init?(guidanceArrow rawValue: String, isRoundabout: Bool) {
        guard let arrow = RideActivityArrow(rawValue: rawValue), arrow != .roundabout else { return nil }
        self = isRoundabout && arrow != .arrive ? .roundabout : arrow
    }

    public var symbolName: String {
        switch self {
        case .straight: "arrow.up"
        case .slightRight: "arrow.up.right"
        case .right: "arrow.turn.up.right"
        case .sharpRight: "arrow.down.right"
        case .slightLeft: "arrow.up.left"
        case .left: "arrow.turn.up.left"
        case .sharpLeft: "arrow.down.left"
        case .uTurn: "arrow.uturn.left"
        case .arrive: "flag.checkered"
        case .roundabout: "arrow.trianglehead.clockwise"
        }
    }
}
