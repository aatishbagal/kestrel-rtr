import BikeKit
import NavKit
import RideActivity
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
    @Environment(ThemeStore.self) private var theme: ThemeStore?
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @Query private var bikes: [Bike]

    @ScaledMetric(relativeTo: .largeTitle) private var markHeight: CGFloat = 28

    var body: some View {
        NavigationStack {
            PullRevealScrollView(onOpened: switchTheme) {
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    mark
                    header
                    TryWithoutBikeCard()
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
            .accessibilityLabel("Kestrel")
            .accessibilityAction(named: "Switch colour theme", switchTheme)
    }

    private func switchTheme() {
        theme?.toggle()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(bikes.displayName)
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Spacer()
            Text(connectionText.title)
                .font(.kestrelSecondaryLabel)
                .layoutPriority(1)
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
private struct HomePreview: View {
    var theme = Theme.red
    var hasFuelHistory = true

    @Environment(\.modelContext) private var modelContext
    @State private var isReady = false

    var body: some View {
        Group {
            if isReady {
                HomeView(session: RideRecordingService(
                    bikeService: MockBikeService(status: .disconnected),
                    locationProvider: CoreLocationProvider(),
                    modelContext: modelContext
                )) { _ in }
            }
        }
        .environment(\.themeGlow, ThemeGlow(theme: theme))
        .preferredColorScheme(.dark)
        .onAppear {
            if hasFuelHistory, !isReady {
                for fill in DemoFuelData.fills(endingBefore: DemoFuelData.fallbackOdometerKm, now: .now) {
                    modelContext.insert(fill)
                }
            }
            isReady = true
        }
    }
}

#Preview("Red", traits: .seededData) { HomePreview() }
#Preview("Slate", traits: .seededData) { HomePreview(theme: .slate) }
#Preview("Red, no fuel history", traits: .seededData) { HomePreview(hasFuelHistory: false) }
#Preview("Slate, no fuel history", traits: .seededData) { HomePreview(theme: .slate, hasFuelHistory: false) }
#endif
