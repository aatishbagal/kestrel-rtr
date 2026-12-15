// The home screen widget's Style setting, and the look it gives the widget in each theme.
public enum WidgetStyleChoice: String, CaseIterable, Hashable, Sendable {
    case matchApp
    case redGlow
    case slate

    public func look(in theme: Theme) -> WidgetLook {
        switch self {
        case .matchApp: theme == .slate ? .slate : .redGlow
        case .redGlow: .redGlow
        case .slate: .slate
        }
    }
}

public enum WidgetLook: Hashable, Sendable {
    case redGlow
    case slate
}
