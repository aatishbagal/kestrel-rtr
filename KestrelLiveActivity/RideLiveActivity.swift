import ActivityKit
import RideActivity
import SwiftUI
import WidgetKit

struct RideLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RideActivityAttributes.self) { context in
            LockScreenView(attributes: context.attributes, state: context.state)
                .environment(\.themeGlow, ThemeGlow(theme: SharedTheme.load()))
                .activityBackgroundTint(context.state.pendingEnd == nil ? Color.box : Color.bone)
                .activitySystemActionForegroundColor(context.state.pendingEnd == nil ? Color.bone : Color.ink)
                .widgetURL(context.state.summary?.rideID.map(RideActivityLink.ride))
        } dynamicIsland: { context in
            RideDynamicIsland.make(attributes: context.attributes, state: context.state)
        }
    }
}

enum RideActivityText {
    static func kindTitle(_ kind: RideActivityAttributes.RideKind) -> String {
        kind == .sortie ? "Sortie" : "Ride"
    }

    // The big line: the distance to the turn, or the route status while there is no turn to show.
    static func headline(_ navigation: RideActivityState.Navigation) -> String {
        guard navigation.status == .onRoute else { return navigation.status.title ?? "" }
        return RideActivityFormatting.guidanceDistance(navigation.distanceToManeuver)
    }

    // The street of the turn, or the destination once arrived.
    static func detail(_ navigation: RideActivityState.Navigation) -> String? {
        switch navigation.status {
        case .onRoute, .arrived: navigation.street
        case .offRoute, .rerouting, .rerouteFailed: nil
        }
    }

    static func arrivalLine(_ navigation: RideActivityState.Navigation) -> String {
        "Arrive \(RideActivityFormatting.arrivalTime(navigation.arrival)) · \(RideActivityFormatting.guidanceDistance(navigation.remainingDistance))"
    }

    static func summaryLine(_ summary: RideActivityState.Summary) -> String {
        "\(summary.distance) · \(summary.duration)"
    }

    static func arrowSymbol(_ navigation: RideActivityState.Navigation) -> String {
        switch navigation.status {
        case .offRoute, .rerouteFailed: "exclamationmark.triangle"
        case .rerouting: "arrow.triangle.2.circlepath"
        case .onRoute, .arrived: navigation.arrow.symbolName
        }
    }
}
