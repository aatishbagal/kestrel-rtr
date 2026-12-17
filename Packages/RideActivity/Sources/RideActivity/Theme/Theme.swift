import Foundation

// The app's colour theme: which colour the glows have. Red is the default.
public enum Theme: String, Codable, CaseIterable, Hashable, Sendable {
    case red
    case slate

    // A theme from a newer version reads as the default instead of failing the whole file or message.
    public init(from decoder: any Decoder) throws {
        self = Theme(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .red
    }

    public var toggled: Theme {
        self == .red ? .slate : .red
    }
}

// The app's copy of the theme for the widgets extension, in the app group. Only the app writes it.
public enum SharedTheme {
    public static let key = "colorTheme"

    public static var defaults: UserDefaults? {
        UserDefaults(suiteName: WidgetSnapshotStore.appGroup)
    }

    public static func load(from defaults: UserDefaults? = SharedTheme.defaults) -> Theme {
        defaults?.string(forKey: key).flatMap(Theme.init(rawValue:)) ?? .red
    }

    public static func save(_ theme: Theme, to defaults: UserDefaults? = SharedTheme.defaults) {
        defaults?.set(theme.rawValue, forKey: key)
    }
}
