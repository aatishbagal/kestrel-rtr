import Foundation

// Where iOS does not run the buttons of a lock screen widget, a tap opens the app with one of these instead and the
// app does the same thing. The app registers no URL scheme, so only its own widgets can send them.
public enum WidgetActionLink: String, CaseIterable, Sendable {
    case startSortie = "start-sortie"
    case endSortie = "end-sortie"
    case walkToBike = "walk-to-bike"

    private static let scheme = "kestrel"
    private static let host = "widget"

    public var url: URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = Self.host
        components.path = "/" + rawValue
        return components.url
    }

    public init?(_ url: URL) {
        guard url.scheme == Self.scheme, url.host() == Self.host else { return nil }
        self.init(rawValue: url.lastPathComponent)
    }
}
