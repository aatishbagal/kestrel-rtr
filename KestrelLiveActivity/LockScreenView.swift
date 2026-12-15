import AppIntents
import RideActivity
import SwiftUI
import WidgetKit

struct LockScreenView: View {
    let attributes: RideActivityAttributes
    let state: RideActivityState

    var body: some View {
        if let summary = state.summary {
            EndedContent(summary: summary)
                .kestrelBox()
        } else if let pendingEnd = state.pendingEnd {
            EndConfirmation(pendingEnd: pendingEnd, distance: state.distance)
                .kestrelLightBox()
        } else if state.isNavigating, let navigation = state.navigation {
            NavigatingContent(navigation: navigation)
                .kestrelBox(glow: .topLeading)
        } else {
            RidingContent(attributes: attributes, state: state)
                .kestrelBox(glow: .topLeading)
        }
    }
}

private struct RidingContent: View {
    let attributes: RideActivityAttributes
    let state: RideActivityState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Label {
                        Text(RideActivityText.kindTitle(attributes.rideKind))
                    } icon: {
                        KestrelMarkIcon()
                    }
                    .font(.kestrelLabelEmphasized)
                    // A long bike name is cut short before the connection status is.
                    HStack(spacing: 0) {
                        if let bikeName = state.bikeName {
                            Text(bikeName)
                            Text(" · ")
                                .layoutPriority(1)
                        }
                        Text(state.connection)
                            .layoutPriority(1)
                    }
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(state.isConnected ? Color.bone : Color.boneSecondary)
                    .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                EndButton(intent: EndRideIntent(.request), label: "End ride")
            }
            RideStats(state: state)
        }
    }
}

struct RideStats: View {
    let state: RideActivityState

    var body: some View {
        let distance = RideActivityFormatting.rideDistanceParts(state.distance)
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                RideTimer(start: state.timerStart)
                    .font(.kestrelBoxNumber(size: 28))
                Text("Ride time")
                    .font(.kestrelCaption)
                    .foregroundStyle(Color.boneSecondary)
            }
            Spacer(minLength: 0)
            Stat(title: "Distance", value: distance.value, unit: distance.unit)
            Stat(title: "Top speed", value: RideActivityFormatting.speedNumber(state.topSpeed), unit: "km/h")
        }
    }
}

struct RideTimer: View {
    let start: Date

    var body: some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

private struct Stat: View {
    let title: String
    let value: String
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.kestrelTileNumber(size: 20))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(unit)
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            Text(title)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NavigatingContent: View {
    let navigation: RideActivityState.Navigation

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: RideActivityText.arrowSymbol(navigation))
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(RideActivityText.headline(navigation))
                        .font(.kestrelBoxNumber())
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let detail = RideActivityText.detail(navigation) {
                        Text(detail)
                            .font(.kestrelLabelEmphasized)
                            .lineLimit(2)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                if navigation.status != .arrived {
                    EndButton(intent: EndNavigationIntent(.request), label: "End navigation")
                }
            }
            if navigation.status != .arrived {
                Text(RideActivityText.arrivalLine(navigation))
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct EndedContent: View {
    let summary: RideActivityState.Summary

    var body: some View {
        HStack(spacing: 14) {
            KestrelMarkIcon()
            VStack(alignment: .leading, spacing: 2) {
                Text("Ride ended")
                    .font(.kestrelLabelEmphasized)
                Text(RideActivityText.summaryLine(summary))
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
            Spacer(minLength: 0)
            if summary.rideID != nil {
                Image(systemName: "chevron.right")
                    .font(.kestrelMeta.weight(.semibold))
                    .foregroundStyle(Color.boneTertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// The lock-screen form of the in-app end confirmation: the same light box, copy and buttons.
struct EndConfirmation: View {
    let pendingEnd: RideActivityState.PendingEnd
    let distance: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                Text(message)
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.inkSecondary)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                switch pendingEnd {
                case .ride:
                    Button("Keep riding", intent: EndRideIntent(.cancel))
                        .buttonStyle(.kestrelInkSubtle)
                    Button("End ride", intent: EndRideIntent(.save))
                        .buttonStyle(.kestrelInk)
                case .shortRide:
                    Button("Discard", intent: EndRideIntent(.discard))
                        .buttonStyle(.kestrelInkSubtle)
                    Button("Save", intent: EndRideIntent(.save))
                        .buttonStyle(.kestrelInk)
                case .navigation:
                    Button("Keep going", intent: EndNavigationIntent(.cancel))
                        .buttonStyle(.kestrelInkSubtle)
                    Button("End", intent: EndNavigationIntent(.end))
                        .buttonStyle(.kestrelInk)
                        .accessibilityLabel("End navigation")
                }
            }
        }
    }

    private var title: String {
        switch pendingEnd {
        case .ride: "End this ride?"
        case .shortRide: "Short ride"
        case .navigation: "End navigation?"
        }
    }

    private var message: String {
        switch pendingEnd {
        case .ride: "Recording stops and the ride is saved to Rides."
        case .shortRide: "This ride covered \(RideActivityFormatting.rideDistance(distance)), under 100 m. Save it anyway or discard it?"
        case .navigation: "Guidance stops. The ride keeps recording."
        }
    }
}

// The same chip as the navigation screen's End button.
struct EndButton<Intent: LiveActivityIntent>: View {
    let intent: Intent
    let label: String

    var body: some View {
        Button(intent: intent) {
            Chip {
                Text("End")
                    .font(.kestrelLabelEmphasized)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
