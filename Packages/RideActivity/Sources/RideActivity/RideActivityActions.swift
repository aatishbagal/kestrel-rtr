import Foundation

public enum RideActivityAction: String, CaseIterable, Sendable {
    case requestEndRide
    case endRide
    case discardRide
    case requestEndNavigation
    case endNavigation
    case cancelEnd
}

@MainActor
public protocol RideActivityActionHandling: AnyObject {
    func handle(_ action: RideActivityAction)
}

// The one hand-off from the Live Activity's intents to the running app. The app registers its
// handler at launch; in the widget extension, or before launch finishes, nothing is registered
// and every action is a no-op.
@MainActor
public final class RideActivityRegistry {
    public static let shared = RideActivityRegistry()

    public weak var handler: (any RideActivityActionHandling)?

    public init() {}

    @discardableResult
    public func perform(_ action: RideActivityAction) -> Bool {
        guard let handler else { return false }
        handler.handle(action)
        return true
    }
}
