import Foundation

public enum WidgetActionError: Error, Hashable, Sendable, CustomLocalizedStringResourceConvertible {
    case appNotReady
    case locationDenied
    case locationUnavailable
    case notSaved

    public var localizedStringResource: LocalizedStringResource {
        switch self {
        case .appNotReady: "Open Kestrel once, then try again."
        case .locationDenied: "Kestrel needs location access. Allow it in Settings, then try again."
        case .locationUnavailable: "Couldn't pin: location unavailable."
        case .notSaved: "Couldn't save this place."
        }
    }
}

@MainActor
public protocol WidgetActionHandling: AnyObject {
    // Starts a sortie, or turns an auto-detected ride that is recording into one.
    func startSortie() throws(WidgetActionError)
    func endRide()
    func openWalkingDirections()
    // Nil, or a pin that no longer exists, opens the places instead.
    func openNavigation(to placeID: UUID?)
    // Returns the new pin's name.
    func pinCurrentLocation() async throws(WidgetActionError) -> String
    // Shows in the app why a sortie could not start.
    func showLocationProblem()
}

// The hand-off from the widgets' and controls' intents to the running app, as RideActivityRegistry is for the Live
// Activity's. Nothing is registered in the widget extension.
@MainActor
public final class WidgetActionRegistry {
    public static let shared = WidgetActionRegistry()

    public weak var handler: (any WidgetActionHandling)?

    public init() {}

    public func requireHandler() throws(WidgetActionError) -> any WidgetActionHandling {
        guard let handler else { throw .appNotReady }
        return handler
    }

    public func setSortieRecording(_ isOn: Bool) throws(WidgetActionError) {
        let handler = try requireHandler()
        if isOn {
            try handler.startSortie()
        } else {
            handler.endRide()
        }
    }
}
