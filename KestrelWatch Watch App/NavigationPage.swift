import SwiftUI
import WatchLink

struct NavigationPage: View {
    let content: NavigationPageContent
    let note: String?
    let repeatInstruction: () -> Void

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        // The whole page is the Double Tap target, so no extra control is drawn.
        Button {
            if content.canRepeat {
                repeatInstruction()
            }
        } label: {
            VStack(spacing: 4) {
                if let symbol = content.arrowSymbol {
                    Image(systemName: symbol)
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.semibold)
                        .frame(maxHeight: .infinity)
                        .layoutPriority(1)
                }
                if let distance = content.distance {
                    Text(distance)
                        .font(.kestrelBoxNumber())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                if !isLuminanceReduced {
                    details
                }
            }
            .foregroundStyle(Color.bone)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .handGestureShortcut(.primaryAction)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.accessibilityLabel)
        .accessibilityHint(content.canRepeat ? "Repeats the instruction on your iPhone." : "")
    }

    @ViewBuilder
    private var details: some View {
        if let status = content.status {
            Text(status)
                .font(.kestrelLabelEmphasized)
                .multilineTextAlignment(.center)
                .frame(maxHeight: content.arrowSymbol == nil ? .infinity : nil)
        }
        if let street = content.street {
            Text(street)
                .font(.kestrelLabel)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
        }
        if let arrivalLine = content.arrivalLine {
            Text(arrivalLine)
                .font(.kestrelMeta)
                .foregroundStyle(Color.boneSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        if let note {
            Text(note)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
                .multilineTextAlignment(.center)
        }
    }
}

#Preview("Far from a turn") {
    WatchPreview(sample: "far")
}

#Preview("Approaching") {
    WatchPreview(sample: "approaching")
}

#Preview("Off route") {
    WatchPreview(sample: "offRoute")
}

#Preview("Rerouting") {
    WatchPreview(sample: "rerouting")
}

#Preview("Arrived") {
    WatchPreview(sample: "arrived")
}

#Preview("No route") {
    WatchPreview(sample: "riding")
}

#Preview("Always-On") {
    WatchPreview(sample: "approaching")
        .environment(\.isLuminanceReduced, true)
}

#Preview("Largest text") {
    WatchPreview(sample: "approaching")
        .dynamicTypeSize(.accessibility5)
}
