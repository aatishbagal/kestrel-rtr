import SwiftData
import SwiftUI

struct HomeParkedContent: View {
    let grid: BentoGrid
    let canStartSortie: Bool
    let startSortie: () -> Void
    let openTab: (RootTabView.Destination) -> Void

    @State private var isSortieExpanded = false

    @Query private var rides: [Ride]

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            bikePhoto
            lifetime
            pinned
            if canStartSortie {
                startSortieBox
                    .padding(.top, 8)
            }
        }
    }

    // The repo's neutral placeholder until the bike photo flow exists.
    private var bikePhoto: some View {
        Image(systemName: "motorcycle")
            .font(.system(size: 110))
            .foregroundStyle(Color.bone)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .kestrelBox(glow: .bottom)
            .frame(height: grid.span(2))
            .accessibilityLabel("Bike photo")
    }

    private var lifetime: some View {
        let stats = LifetimeStats(rides: rides)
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

    // Placeholder places until the Places data model lands in milestone 6.
    private var pinned: some View {
        Button {
            openTab(.navigate)
        } label: {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                SectionTitle(title: "Pinned")
                HStack(spacing: BentoGrid.spacing) {
                    VStack(alignment: .leading, spacing: 2) {
                        Image(systemName: "motorcycle")
                            .font(.title2)
                        Spacer(minLength: 4)
                        Text("Balaji Nagar")
                            .font(.kestrelLabelEmphasized)
                        Text("Parked · 2 hr")
                            .font(.kestrelCaption)
                            .foregroundStyle(Color.boneSecondary)
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                    .kestrelBox(padding: 14)
                    .accessibilityElement(children: .combine)
                    .frame(width: grid.span(2), height: grid.unit)

                    VStack(spacing: BentoGrid.spacing) {
                        PinnedPlace(name: "Home", systemImage: "house.fill")
                        PinnedPlace(name: "Work", systemImage: "briefcase.fill")
                    }
                    .frame(width: grid.unit, height: grid.unit)
                }
            }
        }
        .buttonStyle(.plain)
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
