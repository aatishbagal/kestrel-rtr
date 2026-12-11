import BikeKit
import FuelKit
import SwiftData
import SwiftUI

// Opens the rider's fuel log, or the demo one while Kestrel runs on demo data, which only Developer mode
// offers. The demo log has its own in-memory store, so nothing fake is ever saved with the rider's data.
struct FuelLogScreen: View {
    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @Environment(KestrelBikeService.self) private var bikeService: KestrelBikeService?
    @Environment(LastKnownBikeStore.self) private var lastKnownBike: LastKnownBikeStore?
    @Environment(DeveloperMode.self) private var developerMode: DeveloperMode?

    var body: some View {
        switch BikeSourceRule.effective(stored: bikeSource, isDeveloperModeOn: developerMode?.isOn ?? false) {
        case .real:
            FuelLogView(isDemo: false)
        case .mock:
            let demo = DemoFuelData.container(
                liveOdometerKm: bikeService?.status.telemetry?.odometerKm,
                storedOdometerKm: lastKnownBike?.value(for: .mock)?.odometerKm
            )
            if let demo {
                FuelLogView(isDemo: true)
                    .modelContainer(demo)
                    .id(ObjectIdentifier(demo))
            } else {
                ContentUnavailableView("Demo data is not available", systemImage: "fuelpump")
            }
        }
    }
}

struct FuelLogView: View {
    private enum Sheet: Identifiable {
        case add(OdometerSuggestion?)
        case edit(FuelFill)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let fill): fill.id.uuidString
            }
        }
    }

    let isDemo: Bool

    @Query(sort: [SortDescriptor(\FuelFill.date, order: .reverse), SortDescriptor(\FuelFill.createdAt, order: .reverse)])
    private var fills: [FuelFill]
    @Query private var rides: [Ride]

    @Environment(RideDeletion.self) private var deletion: RideDeletion?
    @Environment(KestrelBikeService.self) private var bikeService: KestrelBikeService?
    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?
    @Environment(LastKnownBikeStore.self) private var lastKnownBike: LastKnownBikeStore?

    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @AppStorage(SettingsKeys.fuelTankCapacityLitres) private var tankCapacity = FuelPreferences.tankCapacityLitres
    @AppStorage(SettingsKeys.fuelReserveLitres) private var reserve: Double?
    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode

    @State private var sheet: Sheet?
    @State private var width: CGFloat = 370

    var body: some View {
        let records = fills.map(\.record)
        let fuelRides = rides.excludingPendingDeletion(deletion).map(\.fuelRide)
        let statistics = FuelStatistics(fills: records, rides: fuelRides)

        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                title
                if records.isEmpty {
                    empty
                } else {
                    TimelineView(.everyMinute) { context in
                        rangeCard(records, rides: fuelRides, now: context.date)
                    }
                    sectionTitle("Statistics")
                    FuelStatsSection(statistics: statistics, grid: BentoGrid(width: width), currencyCode: currencyCode)
                    sectionTitle("Fill-ups")
                    ForEach(fills) { fill in
                        Button {
                            sheet = .edit(fill)
                        } label: {
                            FuelFillRow(fill: fill.record, tank: statistics.tank(closedBy: fill.id), currencyCode: currencyCode)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edits this fill-up")
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .safeAreaInset(edge: .bottom) {
            Button("Add fill-up") {
                sheet = .add(suggestion(records, rides: fuelRides))
            }
            .buttonStyle(.kestrelLight)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                export(records)
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add(let suggestion):
                FuelFillSheet(fill: nil, fills: records, suggestion: suggestion, currencyCode: currencyCode, isDemo: isDemo)
            case .edit(let fill):
                FuelFillSheet(fill: fill, fills: records, suggestion: nil, currencyCode: currencyCode, isDemo: isDemo)
            }
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Fuel log")
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
            if isDemo {
                Text("Demo data. Changes are not kept after Kestrel quits.")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No fill-ups yet")
                .font(.kestrelLabelEmphasized)
            Text("Tap Add fill-up after you next fill the tank. Fill it right up and leave Full tank on: your economy and range appear after the second full fill.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .kestrelBox()
        .accessibilityElement(children: .combine)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.kestrelDetailTitle)
            .textCase(.uppercase)
            .foregroundStyle(Color.bone)
            .padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }

    private func rangeCard(_ records: [FuelFillRecord], rides: [FuelRide], now: Date) -> some View {
        let estimate = FuelRangeEstimate.estimate(
            fills: records,
            odometer: odometer,
            rides: rides,
            tankCapacityLitres: tankCapacity,
            reserveLitres: reserve
        )
        let fuel = BikeStatusBox.Values(status: status, lastKnown: lastKnown, connection: connection?.state).fuel
        return FuelRangeCard(
            estimate: estimate,
            hasFullFill: records.contains(where: \.isFullTank),
            reserveLitres: reserve,
            liveFuel: fuel.source == .live && fuel.litCount != nil ? fuel : nil,
            now: now
        )
    }

    private var status: BikeStatus {
        bikeService?.status ?? .disconnected
    }

    private var lastKnown: LastKnownBike? {
        lastKnownBike?.value(for: bikeSource)
    }

    // A live value is stamped with the time it is read, not the timeline's minute, which can be earlier than
    // a fill-up saved just now.
    private var odometer: OdometerReading? {
        FuelOdometer.reading(status: status, lastKnown: lastKnown, connection: connection?.state, now: .now)
    }

    private func suggestion(_ records: [FuelFillRecord], rides: [FuelRide]) -> OdometerSuggestion? {
        OdometerSuggestion.suggest(odometer: odometer, fills: records, rides: rides)
    }

    private func export(_ records: [FuelFillRecord]) -> some View {
        let allFields = FuelCSVExport(format: .allFields, fills: records, currencyCode: currencyCode, isDemo: isDemo)
        let fuelly = FuelCSVExport(format: .fuelly, fills: records, currencyCode: currencyCode, isDemo: isDemo)
        return Menu {
            ShareLink(item: allFields, preview: SharePreview(allFields.fileName)) {
                Label("All fields", systemImage: "tablecells")
            }
            ShareLink(item: fuelly, preview: SharePreview(fuelly.fileName)) {
                Label("Fuelly format (not verified)", systemImage: "fuelpump")
            }
        } label: {
            Label("Export CSV", systemImage: "square.and.arrow.up")
        }
        .disabled(records.isEmpty)
    }
}

#Preview("No fill-ups") {
    FuelLogPreview(fillCount: 0)
}

#Preview("One fill-up") {
    FuelLogPreview(fillCount: 1)
}

#Preview("Many fill-ups") {
    FuelLogPreview(fillCount: nil)
}

private struct FuelLogPreview: View {
    let fillCount: Int?

    var body: some View {
        if let container = DemoFuelData.makeContainer(fillCount: fillCount) {
            NavigationStack {
                FuelLogView(isDemo: true)
            }
            .modelContainer(container)
            .preferredColorScheme(.dark)
        }
    }
}
