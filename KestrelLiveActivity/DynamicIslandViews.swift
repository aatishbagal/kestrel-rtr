import AppIntents
import RideActivity
import SwiftUI
import WidgetKit

// No glow in the island: it is too small, and DESIGN.md allows glow only on the lock screen box.
enum RideDynamicIsland {
    // Text(timerInterval:) takes all the width it is offered; this keeps the compact timer to its digits.
    static let compactTimerWidth: CGFloat = 52

    static func make(attributes: RideActivityAttributes, state: RideActivityState) -> DynamicIsland {
        DynamicIsland {
            DynamicIslandExpandedRegion(.leading) {
                ExpandedLeading(attributes: attributes, state: state)
            }
            DynamicIslandExpandedRegion(.trailing) {
                ExpandedTrailing(state: state)
            }
            DynamicIslandExpandedRegion(.bottom) {
                ExpandedBottom(state: state)
            }
        } compactLeading: {
            LeadingIcon(state: state)
        } compactTrailing: {
            CompactTrailing(state: state)
        } minimal: {
            LeadingIcon(state: state)
        }
        .keylineTint(Color.bone)
        .widgetURL(state.summary?.rideID.map(RideActivityLink.ride))
    }
}

private struct LeadingIcon: View {
    let state: RideActivityState

    var body: some View {
        if state.isNavigating, let navigation = state.navigation {
            Image(systemName: RideActivityText.arrowSymbol(navigation))
                .foregroundStyle(Color.bone)
        } else {
            KestrelMarkIcon()
        }
    }
}

private struct CompactTrailing: View {
    let state: RideActivityState

    var body: some View {
        Group {
            if let summary = state.summary {
                Text(summary.distance)
            } else if state.isNavigating, let navigation = state.navigation {
                if navigation.status == .onRoute {
                    Text(RideActivityFormatting.guidanceDistance(navigation.distanceToManeuver))
                        .monospacedDigit()
                }
            } else {
                RideTimer(start: state.timerStart)
                    .frame(maxWidth: RideDynamicIsland.compactTimerWidth)
                    .multilineTextAlignment(.trailing)
            }
        }
        .font(.kestrelLabelEmphasized)
        .foregroundStyle(Color.bone)
    }
}

private struct ExpandedLeading: View {
    let attributes: RideActivityAttributes
    let state: RideActivityState

    var body: some View {
        Group {
            if state.pendingEnd != nil {
                EmptyView()
            } else if state.isNavigating, let navigation = state.navigation {
                Image(systemName: RideActivityText.arrowSymbol(navigation))
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityHidden(true)
            } else {
                Label {
                    Text(RideActivityText.kindTitle(attributes.rideKind))
                } icon: {
                    KestrelMarkIcon()
                }
                .font(.kestrelLabelEmphasized)
            }
        }
        .foregroundStyle(Color.bone)
        .padding(.leading, 4)
    }
}

private struct ExpandedTrailing: View {
    let state: RideActivityState

    var body: some View {
        if state.summary != nil || state.pendingEnd != nil {
            EmptyView()
        } else if state.isNavigating, let navigation = state.navigation {
            if navigation.status != .arrived {
                EndButton(intent: EndNavigationIntent(.request), label: "End navigation")
            }
        } else {
            EndButton(intent: EndRideIntent(.request), label: "End ride")
        }
    }
}

private struct ExpandedBottom: View {
    let state: RideActivityState

    var body: some View {
        Group {
            if let summary = state.summary {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ride ended")
                        .font(.kestrelLabelEmphasized)
                    Text(RideActivityText.summaryLine(summary))
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                }
                .accessibilityElement(children: .combine)
            } else if let pendingEnd = state.pendingEnd {
                IslandConfirmation(pendingEnd: pendingEnd)
            } else if state.isNavigating, let navigation = state.navigation {
                VStack(alignment: .leading, spacing: 2) {
                    Text(RideActivityText.headline(navigation))
                        .font(.kestrelBoxNumber(size: 28))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let detail = RideActivityText.detail(navigation) {
                        Text(detail)
                            .font(.kestrelLabelEmphasized)
                            .lineLimit(1)
                    }
                    if navigation.status != .arrived {
                        Text(RideActivityText.arrivalLine(navigation))
                            .font(.kestrelSecondaryLabel)
                            .foregroundStyle(Color.boneSecondary)
                            .lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            } else {
                RideStats(state: state)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color.bone)
        .padding(.horizontal, 4)
    }
}

// The island is always black, so this uses the dark-surface buttons rather than the lock screen's light box.
private struct IslandConfirmation: View {
    let pendingEnd: RideActivityState.PendingEnd

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.kestrelLabelEmphasized)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 10) {
                switch pendingEnd {
                case .ride:
                    Button("Keep riding", intent: EndRideIntent(.cancel))
                        .buttonStyle(.kestrelDark)
                    Button("End ride", intent: EndRideIntent(.save))
                        .buttonStyle(.kestrelLight)
                case .shortRide:
                    Button("Discard", intent: EndRideIntent(.discard))
                        .buttonStyle(.kestrelDark)
                    Button("Save", intent: EndRideIntent(.save))
                        .buttonStyle(.kestrelLight)
                case .navigation:
                    Button("Keep going", intent: EndNavigationIntent(.cancel))
                        .buttonStyle(.kestrelDark)
                    Button("End", intent: EndNavigationIntent(.end))
                        .buttonStyle(.kestrelLight)
                        .accessibilityLabel("End navigation")
                }
            }
        }
    }

    private var title: String {
        switch pendingEnd {
        case .ride: "End this ride?"
        case .shortRide: "Short ride, under 100 m"
        case .navigation: "End navigation?"
        }
    }
}
