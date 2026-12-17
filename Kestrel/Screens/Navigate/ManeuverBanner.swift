import NavKit
import SwiftUI

struct ManeuverBanner: View {
    enum Content: Hashable {
        case maneuver(next: UpcomingManeuver, following: UpcomingManeuver?)
        case locating
        case rerouting
        case findingRoute
        case offRoute
        case arrived(destinationName: String)
    }

    let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch content {
            case .maneuver(let next, let following):
                maneuver(next, following: following)
            case .locating:
                progress("Finding your position")
            case .rerouting:
                progress(GuidancePhrasing.rerouting)
            case .findingRoute:
                progress("Finding a route")
            case .offRoute:
                status("Off route", detail: "Head back to the route, or try again below.", systemImage: "exclamationmark.triangle")
            case .arrived(let name):
                status("Arrived", detail: name, systemImage: GuidanceArrowSymbol.name(for: .arrive))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color.bone)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous))
    }

    private func maneuver(_ next: UpcomingManeuver, following: UpcomingManeuver?) -> some View {
        let distance = GuidanceFormatting.distance(next.distance)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: next.maneuver.symbolName)
                    .font(.largeTitle.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(distance)
                        .font(.kestrelBoxNumber())
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .smooth, value: distance)
                    Text(GuidancePhrasing.title(for: next.maneuver))
                        .font(.kestrelLabelEmphasized)
                        .lineLimit(2)
                }
            }
            if let following {
                HStack(spacing: 8) {
                    Text("Then")
                        .foregroundStyle(Color.boneSecondary)
                    Image(systemName: following.maneuver.symbolName)
                    Text(GuidancePhrasing.title(for: following.maneuver))
                        .lineLimit(1)
                }
                .font(.kestrelSecondaryLabel)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GuidancePhrasing.bannerAccessibility(next: next, following: following))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func progress(_ title: String) -> some View {
        HStack(spacing: 14) {
            ProgressView()
                .tint(Color.bone)
            Text(title)
                .font(.kestrelLabelEmphasized)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func status(_ title: String, detail: String, systemImage: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.largeTitle.weight(.semibold))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.kestrelLabelEmphasized)
                Text(detail)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
