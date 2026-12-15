import BikeKit
import NavKit
import SwiftData
import SwiftUI

struct HomeView: View {
    let session: RideRecordingService
    let openTab: (RootTabView.Destination) -> Void
    var openRoute: (NavigationDestination) -> Void = { _ in }
    // Opens the fuel screen in the Garage tab.
    var openFuelLog: () -> Void = {}

    @State private var width: CGFloat = 370

    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?
    @Environment(LastKnownBikeStore.self) private var lastKnownBike: LastKnownBikeStore?
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @Query private var bikes: [Bike]

    @ScaledMetric(relativeTo: .largeTitle) private var markHeight: CGFloat = 28

    var body: some View {
        NavigationStack {
            PullRevealScrollView {
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    mark
                    header
                    NotificationCard()
                    HomeParkedContent(
                        grid: BentoGrid(width: width),
                        bikeStatus: session.status,
                        canStartSortie: session.activeRide == nil,
                        startSortie: { session.startSortie() },
                        openTab: openTab,
                        openRoute: openRoute,
                        openFuelLog: openFuelLog
                    )
                }
                // Takes the screen's width rather than the boxes', which the ride screen above can leave at landscape size.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .animation(.smooth, value: session.activeRide == nil)
            } reveal: { progress in
                KestrelMarkReveal(progress: progress)
            }
            .background(Color.background)
            .toolbar(.hidden, for: .navigationBar)
        }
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
            Text(bikes.displayName)
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
            Spacer()
            Text(connectionText.title)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(connectionText.isActive ? Color.bone : Color.boneSecondary)
        }
    }

    private var connectionText: BikeConnectionText.Home {
        BikeConnectionText.home(
            connection?.state,
            status: session.status,
            lastKnown: lastKnownBike?.value(for: bikeSource),
            isStalled: connection?.isStreamStalled ?? false,
            showsPairingPrompt: connection?.showsPairingPrompt ?? false,
            now: .now
        )
    }
}

#if DEBUG
#Preview(traits: .seededData) {
    @Previewable @Environment(\.modelContext) var modelContext
    let session = RideRecordingService(bikeService: MockBikeService(status: .disconnected), locationProvider: CoreLocationProvider(), modelContext: modelContext)
    HomeView(session: session) { _ in }
        .preferredColorScheme(.dark)
}
#endif
