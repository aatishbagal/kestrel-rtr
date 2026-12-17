import NavKit
import SwiftUI

struct NavigationBottomPanel: View {
    enum Content: Hashable {
        case progress(arrival: Date, remainingTime: TimeInterval, remainingDistance: Double)
        case rerouteFailed(RouteError?, isRetrying: Bool)
        case arrived
    }

    let destination: NavigationDestination
    let content: Content
    let end: () -> Void
    let retry: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var isConfirmingEnd = false

    var body: some View {
        VStack(spacing: BentoGrid.spacing) {
            VStack(alignment: .leading, spacing: 14) {
                header
                switch content {
                case .progress(let arrival, let remainingTime, let remainingDistance):
                    tiles(arrival: arrival, remainingTime: remainingTime, remainingDistance: remainingDistance)
                case .rerouteFailed(let error, let isRetrying):
                    unavailable(error, isRetrying: isRetrying)
                case .arrived:
                    EmptyView()
                }
            }
            .kestrelBox()

            if content == .arrived {
                Button(action: end) {
                    Label("Done", systemImage: "checkmark")
                        .font(.kestrelLabelEmphasized)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.kestrelLightBox)
                .accessibilityHint("Ends navigation")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, BentoGrid.spacing)
        .confirmationDialog("End navigation?", isPresented: $isConfirmingEnd, titleVisibility: .visible) {
            Button("End navigation", role: .destructive, action: end)
        } message: {
            Text("Guidance to \(destination.name) stops.")
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(destination.name)
                    .font(.kestrelLabelEmphasized)
                    .lineLimit(2)
                if let address = destination.address, !address.isEmpty {
                    Text(address)
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if content != .arrived {
                Button {
                    isConfirmingEnd = true
                } label: {
                    Chip {
                        Text("End")
                            .font(.kestrelLabelEmphasized)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("End navigation")
            }
        }
    }

    private func tiles(arrival: Date, remainingTime: TimeInterval, remainingDistance: Double) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            SummaryTile("Arrive", value: GuidanceFormatting.arrivalTime(arrival))
            SummaryTile("Remaining", value: GuidanceFormatting.remainingTime(remainingTime))
            SummaryTile("Distance", value: GuidanceFormatting.distance(remainingDistance))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GuidancePhrasing.panelAccessibility(arrival: arrival, remainingTime: remainingTime, remainingDistance: remainingDistance))
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func unavailable(_ error: RouteError?, isRetrying: Bool) -> some View {
        ContentUnavailableView {
            Label(error?.title ?? GuidancePhrasing.rerouteFailed, systemImage: error?.systemImage ?? RouteError.noRoute.systemImage)
        } description: {
            Text(error?.message ?? "Kestrel keeps trying while you ride. Check your connection, or try again now.")
        } actions: {
            Button(action: retry) {
                Chip {
                    if isRetrying {
                        ProgressView()
                            .tint(Color.bone)
                            .accessibilityLabel("Finding a route")
                    } else {
                        Text("Try again")
                            .font(.kestrelLabelEmphasized)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isRetrying)
        }
        .foregroundStyle(Color.bone, Color.boneSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
