import BikeKit
import FuelKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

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
        case addService(OdometerSuggestion?)
        case editService(ServiceRecord)
        case importFile(CSVTable)

        var id: String {
            switch self {
            case .add: "add"
            case .edit(let fill): fill.id.uuidString
            case .addService: "addService"
            case .editService(let record): record.id.uuidString
            case .importFile: "import"
            }
        }
    }

    enum Segment: String, CaseIterable, Identifiable {
        case fuel = "Fuel"
        case service = "Service"

        var id: Self { self }
    }

    let isDemo: Bool

    @Query(sort: [SortDescriptor(\FuelFill.date, order: .reverse), SortDescriptor(\FuelFill.createdAt, order: .reverse)])
    private var fills: [FuelFill]
    @Query(sort: [SortDescriptor(\ServiceRecord.date, order: .reverse), SortDescriptor(\ServiceRecord.createdAt, order: .reverse)])
    private var serviceRecords: [ServiceRecord]
    @Query private var intervalSettings: [ServiceIntervalSetting]
    @Query private var rides: [Ride]

    @Environment(RideDeletion.self) private var deletion: RideDeletion?
    @Environment(KestrelBikeService.self) private var bikeService: KestrelBikeService?
    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?
    @Environment(LastKnownBikeStore.self) private var lastKnownBike: LastKnownBikeStore?
    @Environment(\.modelContext) private var modelContext

    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @AppStorage(SettingsKeys.fuelTankCapacityLitres) private var tankCapacity = FuelPreferences.tankCapacityLitres
    @AppStorage(SettingsKeys.fuelReserveLitres) private var reserve: Double?
    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode
    @AppStorage(SettingsKeys.fuelLastImportBatch) private var lastImportBatch = ""
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var segment = Segment.fuel
    @State private var sheet: Sheet?
    @State private var width: CGFloat = 370
    @State private var isChoosingFile = false
    @State private var isConfirmingUndo = false
    @State private var importMessage: String?

    var body: some View {
        let records = fills.map(\.record)
        let services = serviceRecords.map(\.record)
        let fuelRides = rides.excludingPendingDeletion(deletion).map(\.fuelRide)
        let statistics = FuelStatistics(fills: records, rides: fuelRides)
        let costs = CostsSummary(fills: records, services: services, now: .now)

        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                title
                Picker("Log", selection: $segment) {
                    ForEach(Segment.allCases) { segment in
                        Text(segment.rawValue).tag(segment)
                    }
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(trigger: segment) { _, _ in
                    isHapticsEnabled ? .selection : nil
                }
                switch segment {
                case .fuel:
                    fuelContent(records, statistics: statistics, rides: fuelRides, costs: costs)
                case .service:
                    serviceContent(services, fills: records, costs: costs)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .safeAreaInset(edge: .bottom) {
            Group {
                switch segment {
                case .fuel:
                    Button("Add fill-up") {
                        sheet = .add(suggestion(records, rides: fuelRides))
                    }
                case .service:
                    Button("Add service") {
                        sheet = .addService(suggestion(records, rides: fuelRides))
                    }
                }
            }
            .buttonStyle(.kestrelLight)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                importMenu(records, services: services)
            }
            ToolbarItem(placement: .primaryAction) {
                export(records, services: services)
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .add(let suggestion):
                FuelFillSheet(fill: nil, fills: records, suggestion: suggestion, currencyCode: currencyCode, isDemo: isDemo)
            case .edit(let fill):
                FuelFillSheet(fill: fill, fills: records, suggestion: nil, currencyCode: currencyCode, isDemo: isDemo)
            case .addService(let suggestion):
                ServiceRecordSheet(record: nil, suggestion: suggestion, customNames: customNames(services), currencyCode: currencyCode, isDemo: isDemo)
            case .editService(let record):
                ServiceRecordSheet(record: record, suggestion: nil, customNames: customNames(services), currencyCode: currencyCode, isDemo: isDemo)
            case .importFile(let table):
                FuelImportSheet(
                    table: table,
                    fills: records,
                    services: services,
                    currencyCode: currencyCode,
                    onImported: { lastImportBatch = $0.uuidString },
                    onUndone: { batchID in
                        if lastImportBatch == batchID.uuidString {
                            lastImportBatch = ""
                        }
                    }
                )
            }
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { result in
            open(result)
        }
        .confirmationDialog("Undo the last import?", isPresented: $isConfirmingUndo, titleVisibility: .visible) {
            Button("Undo last import", role: .destructive) { undoLastImport() }
        } message: {
            Text("Removes only the fill-ups and service entries that import added. Nothing else changes.")
        }
        .alert("Import", isPresented: Binding { importMessage != nil } set: { if !$0 { importMessage = nil } }) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
    }

    @ViewBuilder
    private func fuelContent(_ records: [FuelFillRecord], statistics: FuelStatistics, rides: [FuelRide], costs: CostsSummary) -> some View {
        if records.isEmpty {
            empty
            if costs.hasData {
                costsSection(costs)
            }
        } else {
            TimelineView(.everyMinute) { context in
                rangeCard(records, rides: rides, now: context.date)
            }
            sectionTitle("Statistics")
            FuelStatsSection(statistics: statistics, grid: BentoGrid(width: width), currencyCode: currencyCode)
            if costs.hasData {
                costsSection(costs)
            }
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

    @ViewBuilder
    private func serviceContent(_ services: [ServiceLogRecord], fills records: [FuelFillRecord], costs: CostsSummary) -> some View {
        let current = ServiceSchedule.currentOdometerKm(bike: odometer?.km, fills: records, services: services)
        if costs.hasData {
            costsSection(costs)
        }
        sectionTitle("Schedule")
        ServiceScheduleBox(
            schedule: ServiceSchedule.schedule(intervals: intervalSettings.map(\.interval), records: services, currentOdometerKm: current, now: .now),
            records: services,
            currentOdometerKm: current
        )
        sectionTitle("Service")
        if serviceRecords.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("No service entries yet")
                    .font(.kestrelLabelEmphasized)
                Text("Tap Add service after the next oil change, wash or repair. Several services done together go in one entry.")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .kestrelBox()
            .accessibilityElement(children: .combine)
        } else {
            ForEach(serviceRecords) { record in
                Button {
                    sheet = .editService(record)
                } label: {
                    ServiceRecordRow(record: record.record, currencyCode: currencyCode)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edits this service entry")
            }
        }
    }

    private func costsSection(_ costs: CostsSummary) -> some View {
        Group {
            sectionTitle("Costs")
            CostsSection(summary: costs, grid: BentoGrid(width: width), currencyCode: currencyCode)
        }
    }

    private func customNames(_ services: [ServiceLogRecord]) -> [String] {
        services.flatMap(\.serviceNames).filter { !ServiceNames.isPreset($0) }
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

    private func export(_ records: [FuelFillRecord], services: [ServiceLogRecord]) -> some View {
        let allFields = FuelCSVExport(format: .allFields, fills: records, currencyCode: currencyCode, isDemo: isDemo)
        let fuelly = FuelCSVExport(format: .fuelly, fills: records, currencyCode: currencyCode, isDemo: isDemo)
        let serviceLog = ServiceCSVExport(records: services, currencyCode: currencyCode, isDemo: isDemo)
        return Menu {
            ShareLink(item: allFields, preview: SharePreview(allFields.fileName)) {
                Label("All fields", systemImage: "tablecells")
            }
            .disabled(records.isEmpty)
            ShareLink(item: fuelly, preview: SharePreview(fuelly.fileName)) {
                Label("Fuelly format (not verified)", systemImage: "fuelpump")
            }
            .disabled(records.isEmpty)
            ShareLink(item: serviceLog, preview: SharePreview(serviceLog.fileName)) {
                Label("Export service log (CSV)", systemImage: "wrench.and.screwdriver")
            }
            .disabled(services.isEmpty)
        } label: {
            Label("Export CSV", systemImage: "square.and.arrow.up")
        }
        .disabled(records.isEmpty && services.isEmpty)
    }

    private func importMenu(_ records: [FuelFillRecord], services: [ServiceLogRecord]) -> some View {
        Menu {
            Button {
                isChoosingFile = true
            } label: {
                Label("Import from CSV file", systemImage: "doc.text")
            }
            if lastImportIsPresent {
                Button(role: .destructive) {
                    isConfirmingUndo = true
                } label: {
                    Label("Undo last import", systemImage: "arrow.uturn.backward")
                }
            }
        } label: {
            Label("Import", systemImage: "square.and.arrow.down")
        }
    }

    // The last import's batch id, while any of its records are still in the log.
    private var lastImportID: UUID? {
        UUID(uuidString: lastImportBatch)
    }

    private var lastImportIsPresent: Bool {
        guard let lastImportID else { return false }
        return fills.contains { $0.importBatchID == lastImportID } || serviceRecords.contains { $0.importBatchID == lastImportID }
    }

    private func open(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else {
            importMessage = "Kestrel could not open this file."
            return
        }
        Task {
            do {
                sheet = .importFile(try await FuelHistoryFile.read(url))
            } catch let failure as FuelHistoryFile.Failure {
                importMessage = failure.message
            } catch {
                importMessage = FuelHistoryFile.Failure.unreadable.message
            }
        }
    }

    private func undoLastImport() {
        guard let lastImportID else { return }
        let saver = FuelHistorySaver(modelContainer: modelContext.container)
        Task {
            do {
                let removed = try await saver.undo(batchID: lastImportID)
                lastImportBatch = ""
                importMessage = "Removed \(FuelText.count(removed.fills, "fill-up", "fill-ups")) and \(FuelText.count(removed.services, "service entry", "service entries"))."
            } catch {
                importMessage = "The import could not be undone."
            }
        }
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
