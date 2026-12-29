import Foundation

// The typeface of titles and big numbers. SF Pro Expanded is the default; everything else is always SF Pro.
public enum DisplayTypeface: String, Codable, CaseIterable, Hashable, Sendable {
    case system
    case panchang

    // A typeface from a newer version reads as the default instead of failing the whole message.
    public init(from decoder: any Decoder) throws {
        self = DisplayTypeface(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .system
    }
}

// The app's copy of the typeface for the widgets extension, in the app group. Only the app writes it.
public enum SharedTypeface {
    public static let key = "displayTypeface"

    public static func load(from defaults: UserDefaults? = SharedTheme.defaults) -> DisplayTypeface {
        defaults?.string(forKey: key).flatMap(DisplayTypeface.init(rawValue:)) ?? .system
    }

    public static func save(_ typeface: DisplayTypeface, to defaults: UserDefaults? = SharedTheme.defaults) {
        defaults?.set(typeface.rawValue, forKey: key)
    }
}
