import BikeKit
import SwiftData
import SwiftUI

struct HomeView: View {
    let session: RideRecordingService
    let openTab: (RootTabView.Destination) -> Void

    static let markRevealDistance: CGFloat = 96
    static let markRevealSteps = 8

    @State private var width: CGFloat = 370
    @State private var overscroll: CGFloat = 0
    @State private var isDragging = false

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @ScaledMetric(relativeTo: .largeTitle) private var markHeight: CGFloat = 28

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                mark
                header
                HomeParkedContent(
                    grid: BentoGrid(width: width),
                    canStartSortie: session.activeRide == nil,
                    startSortie: { session.startSortie() },
                    openTab: openTab
                )
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .animation(.smooth, value: session.activeRide == nil)
            .overlay(alignment: .bottom) {
                // Sits just past the end of the content, centred in the gap the pull opens up.
                KestrelMarkReveal(progress: markRevealProgress)
                    .alignmentGuide(.bottom) { $0[VerticalAlignment.center] - overscroll / 2 }
                    .animation(.smooth(duration: 0.25), value: isDragging)
            }
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            let maxOffset = max(geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height, -geometry.contentInsets.top)
            return max(geometry.contentOffset.y - maxOffset, 0)
        } action: { _, overscroll in
            self.overscroll = overscroll
        }
        .onScrollPhaseChange { _, phase in
            isDragging = phase == .interacting
        }
        .sensoryFeedback(trigger: Int(markRevealProgress * Double(Self.markRevealSteps))) { old, new in
            guard isHapticsEnabled, new > old else { return nil }
            if new == Self.markRevealSteps {
                return .impact(flexibility: .rigid, intensity: 0.8)
            }
            return .impact(flexibility: .soft, intensity: 0.3 + 0.7 * Double(new) / Double(Self.markRevealSteps))
        }
        .background(Color.background)
    }

    // Only while the finger is pulling: a fling that bounces off the end, or letting go, shows nothing.
    private var markRevealProgress: Double {
        guard isDragging else { return 0 }
        return min(max(overscroll / Self.markRevealDistance, 0), 1)
    }

    private var mark: some View {
        Image(.kestrelMark)
            .resizable()
            .scaledToFit()
            .frame(height: markHeight)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("RTR 200 4V")
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
            Spacer()
            Text(connectionText)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(session.status.connection == .connected ? Color.bone : Color.boneSecondary)
        }
    }

    private var connectionText: String {
        switch session.status.connection {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        }
    }
}

#Preview(traits: .seededData) {
    @Previewable @Environment(\.modelContext) var modelContext
    let session = RideRecordingService(bikeService: MockBikeService(status: .disconnected), locationProvider: CoreLocationProvider(), modelContext: modelContext)
    HomeView(session: session) { _ in }
        .preferredColorScheme(.dark)
}
