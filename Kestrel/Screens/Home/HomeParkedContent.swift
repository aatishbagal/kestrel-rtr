import BikeKit
import NavKit
import SwiftData
import SwiftUI

struct HomeParkedContent: View {
    let grid: BentoGrid
    let bikeStatus: BikeStatus
    let canStartSortie: Bool
    let startSortie: () -> Void
    let openTab: (RootTabView.Destination) -> Void
    // Opens the Navigate tab with a route to this destination ready to start.
    let openRoute: (NavigationDestination) -> Void
    let openFuelLog: () -> Void

    @State private var isSortieExpanded = false

    @Query private var rides: [Ride]
    @Environment(RideDeletion.self) private var deletion: RideDeletion?
    @Environment(LastKnownBikeStore.self) private var lastKnownBike: LastKnownBikeStore?
    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @Query(sort: [SortDescriptor(\Place.sortOrder), SortDescriptor(\Place.createdAt)]) private var places: [Place]

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            bikeBox
            fuel
            pinned
            if canStartSortie {
                startSortieBox
                    .padding(.top, 8)
            }
            lifetime
        }
    }

    private var bikeBox: some View {
        BikeStatusBox(
            status: bikeStatus,
            lastKnown: lastKnownBike?.value(for: bikeSource),
            connection: connection?.state
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    private var fuel: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: BentoGrid.spacing) {
                fuelBox(now: context.date)
                DemoDataScope { _ in
                    HomeFuelBoxes(
                        grid: grid,
                        odometer: FuelOdometer.reading(
                            status: bikeStatus,
                            lastKnown: lastKnownBike?.value(for: bikeSource),
                            connection: connection?.state,
                            now: context.date
                        ),
                        openFuelLog: openFuelLog
                    )
                }
            }
        }
    }

    private func fuelBox(now: Date) -> some View {
        let values = BikeStatusBox.Values(status: bikeStatus, lastKnown: lastKnownBike?.value(for: bikeSource), connection: connection?.state)
        return Button(action: openFuelLog) {
            VStack(spacing: BentoGrid.spacing) {
                FuelGauge(reading: values.fuel, now: now)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RidingModeStrip(mode: RidingModeStrip.mode(bikeStatus, connection: connection?.state))
            }
            .padding(.vertical, BentoGrid.spacing)
            .kestrelBox()
            .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the fuel log in Garage")
    }

    private var lifetime: some View {
        let stats = LifetimeStats(rides: rides.excludingPendingDeletion(deletion))
        return Button {
            openTab(.rides)
        } label: {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                SectionTitle(title: "Lifetime")
                HStack(spacing: BentoGrid.spacing) {
                    StatBox(title: "Distance", value: (stats.distance / 1000).formatted(.number.precision(.fractionLength(1))), unit: "km")
                        .frame(width: grid.span(2), height: grid.unit)
                    StatBox(title: "Rides", value: stats.rideCount.formatted())
                        .frame(width: grid.unit, height: grid.unit)
                }
                HStack(spacing: BentoGrid.spacing) {
                    StatBox(title: "Top speed", value: stats.topSpeed.map { Int($0.rounded()).formatted() } ?? "—", unit: "km/h", glow: .topLeading)
                        .frame(width: grid.unit, height: grid.unit)
                    StatBox(title: "Time ridden", value: Duration.seconds(stats.timeRidden).formatted(.units(allowed: [.hours, .minutes], width: .narrow)))
                        .frame(width: grid.span(2), height: grid.unit)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var pinned: some View {
        let pins = Array(places.pinned.prefix(2))
        return VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            Button {
                openTab(.navigate)
            } label: {
                SectionTitle(title: "Pinned")
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: BentoGrid.spacing) {
                parkedBox(places.parked)
                    .frame(width: grid.span(pins.isEmpty ? 3 : 2), height: grid.unit)

                if !pins.isEmpty {
                    VStack(spacing: BentoGrid.spacing) {
                        ForEach(pins) { place in
                            Button {
                                openRoute(place.destination)
                            } label: {
                                PinnedPlace(name: place.name, systemImage: place.symbolName)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows the route in Navigate")
                        }
                    }
                    .frame(width: grid.unit, height: grid.unit)
                }
            }
        }
    }

    @ViewBuilder
    private func parkedBox(_ parked: Place?) -> some View {
        if let parked {
            // Stays in Kestrel: Navigate shows the parked spot, and its card there has walking directions.
            Button {
                openTab(.navigate)
            } label: {
                TimelineView(.everyMinute) { context in
                    ParkedPlace(
                        name: parked.name,
                        detail: "Parked · \(parked.elapsedText(now: context.date) ?? "now")",
                        actionSystemImage: "figure.walk"
                    )
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Navigate")
        } else {
            Button {
                openTab(.navigate)
            } label: {
                ParkedPlace(name: "No parked spot", detail: "Saved when your bike disconnects")
            }
            .buttonStyle(.plain)
        }
    }

    private var startSortieBox: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                withAnimation(.smooth) {
                    isSortieExpanded.toggle()
                }
            } label: {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Start sortie")
                            .font(.kestrelDetailTitle)
                            .textCase(.uppercase)
                        Text("Record manually. Everyday rides are detected on their own.")
                            .font(.kestrelSecondaryLabel)
                            .foregroundStyle(Color.inkSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isSortieExpanded ? "xmark" : "play.fill")
                        .font(.title2)
                        .contentTransition(.symbolEffect(.replace))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isSortieExpanded ? "Hides the start slider" : "Shows a slider to confirm")

            if isSortieExpanded {
                SlideToConfirm(title: "Slide to start", systemImage: "play.fill", appearance: .onLight) {
                    isSortieExpanded = false
                    startSortie()
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .kestrelLightBox()
    }
}

private struct SectionTitle: View {
    let title: String

    var body: some View {
        HStack {
            Text(title)
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.kestrelMeta.weight(.semibold))
                .foregroundStyle(Color.boneTertiary)
                .accessibilityHidden(true)
        }
        .padding(.top, 12)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct ParkedPlace: View {
    let name: String
    let detail: String
    var actionSystemImage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                Image(systemName: "motorcycle")
                    .font(.title2)
                Spacer(minLength: 4)
                if let actionSystemImage {
                    Image(systemName: actionSystemImage)
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                        .accessibilityHidden(true)
                }
            }
            Spacer(minLength: 4)
            Text(name)
                .font(.kestrelLabelEmphasized)
                .lineLimit(1)
            Text(detail)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
                .lineLimit(1)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .kestrelBox(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

private struct PinnedPlace: View {
    let name: String
    let systemImage: String

    var body: some View {
        HStack {
            Text(name)
                .font(.kestrelSecondaryLabel)
            Spacer(minLength: 4)
            Image(systemName: systemImage)
                .font(.kestrelMeta)
                .foregroundStyle(Color.boneSecondary)
                .accessibilityHidden(true)
        }
        .frame(maxHeight: .infinity)
        .kestrelBox(cornerRadius: KestrelRadius.listRow, padding: 14)
    }
}
