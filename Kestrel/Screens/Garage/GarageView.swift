import BikeKit
import FuelKit
import SwiftData
import SwiftUI

// The screens inside the Garage tab.
enum GarageDestination: Hashable {
    case fuel
    case service
    case documents
    case costs
    case document(UUID)

    // The screens to push, so that Back from a document leads to the list.
    var path: [GarageDestination] {
        switch self {
        case .document: [.documents, self]
        case .fuel, .service, .documents, .costs: [self]
        }
    }
}

// Shows the rider's own records, or demo ones while Kestrel runs on demo data. Demo mode's whole store is sample
// data already; Developer mode's mock bike brings a store of its own here.
// The demo store is in memory, so nothing fake is ever saved with the rider's data.
struct DemoDataScope<Content: View>: View {
    @ViewBuilder let content: (_ isDemo: Bool) -> Content

    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @Environment(\.isDemoMode) private var isDemoMode
    @Environment(KestrelBikeService.self) private var bikeService: KestrelBikeService?
    @Environment(LastKnownBikeStore.self) private var lastKnownBike: LastKnownBikeStore?
    @Environment(DeveloperMode.self) private var developerMode: DeveloperMode?

    var body: some View {
        if isDemoMode {
            content(true)
        } else {
            riderOrMock
        }
    }

    @ViewBuilder
    private var riderOrMock: some View {
        switch BikeSourceRule.effective(stored: bikeSource, isDeveloperModeOn: developerMode?.isOn ?? false) {
        case .real:
            content(false)
        case .mock:
            let demo = DemoFuelData.container(
                liveOdometerKm: bikeService?.status.telemetry?.odometerKm,
                storedOdometerKm: lastKnownBike?.value(for: .mock)?.odometerKm
            )
            if let demo {
                content(true)
                    .modelContainer(demo)
                    .id(ObjectIdentifier(demo))
            } else {
                ContentUnavailableView("Demo data is not available", systemImage: "wrench.and.screwdriver")
            }
        }
    }
}

struct GarageScreen: View {
    // A screen asked for from elsewhere: the fuel gauge on Home, Settings or a tapped reminder. Cleared once open.
    @Binding var opened: GarageDestination?

    @State private var path: [GarageDestination] = []

    var body: some View {
        DemoDataScope { isDemo in
            NavigationStack(path: $path) {
                GarageView(isDemo: isDemo)
                    .navigationDestination(for: GarageDestination.self) { destination in
                        switch destination {
                        case .fuel: FuelLogView(isDemo: isDemo)
                        case .service: FuelLogView(isDemo: isDemo, segment: .service)
                        case .documents: DocumentsView(isDemo: isDemo)
                        case .costs: CostsView(isDemo: isDemo)
                        case .document(let id):
                            DocumentDetailView(id: id, isDemo: isDemo) { renewed in
                                path = GarageDestination.document(renewed).path
                            }
                        }
                    }
            }
        }
        .onChange(of: opened, initial: true) { _, destination in
            guard let destination else { return }
            path = destination.path
            opened = nil
        }
    }
}

struct GarageView: View {
    let isDemo: Bool

    @Query private var fills: [FuelFill]
    @Query private var serviceRecords: [ServiceRecord]
    @Query private var intervalSettings: [ServiceIntervalSetting]
    @Query private var documents: [BikeDocument]
    @Query private var rides: [Ride]

    @Environment(RideDeletion.self) private var deletion: RideDeletion?
    @Environment(KestrelBikeService.self) private var bikeService: KestrelBikeService?
    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?
    @Environment(LastKnownBikeStore.self) private var lastKnownBike: LastKnownBikeStore?

    @AppStorage(SettingsKeys.bikeSource) private var bikeSource = BikeSource.real
    @AppStorage(SettingsKeys.fuelTankCapacityLitres) private var tankCapacity = FuelPreferences.tankCapacityLitres
    @AppStorage(SettingsKeys.fuelReserveLitres) private var reserve: Double?
    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode

    var body: some View {
        let fillRecords = fills.map(\.record)
        let services = serviceRecords.map(\.record)
        let documentRecords = documents.map(\.record)

        ScrollView {
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    GarageTitle(title: "Garage", isDemo: isDemo)
                    GarageBikeBox(odometer: odometer, now: context.date)
                    AdaptiveBoxes {
                        fuelBox(fillRecords)
                        serviceBox(services, fills: fillRecords, now: context.date)
                        documentsBox(documentRecords, now: context.date)
                        costsBox(CostsSummary(fills: fillRecords, services: services, documents: documentRecords, now: .now))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func fuelBox(_ records: [FuelFillRecord]) -> some View {
        let fuelRides = rides.excludingPendingDeletion(deletion).map(\.fuelRide)
        let estimate = FuelRangeEstimate.estimate(
            fills: records,
            odometer: odometer,
            rides: fuelRides,
            tankCapacityLitres: tankCapacity,
            reserveLitres: reserve
        )
        let economy = FuelStatistics(fills: records, rides: fuelRides).overallKmPerLitre
        return GarageBox(title: "Fuel", destination: .fuel) {
            GarageNumber(value: estimate.map { $0.wholeKm.formatted() } ?? "—", unit: estimate == nil ? nil : "km", caption: "Estimated range")
            if let last = records.chronological().last {
                GarageLine("Last fill \(FuelText.date(last.date)), \(FuelText.litres(last.litres)) L")
                GarageLine("Overall economy \(FuelText.economy(economy)) km/l")
            } else {
                GarageLine("No fill-ups yet")
            }
        }
    }

    private func serviceBox(_ records: [ServiceLogRecord], fills: [FuelFillRecord], now: Date) -> some View {
        let schedule = ServiceSchedule.schedule(
            intervals: intervalSettings.map(\.interval),
            records: records,
            currentOdometerKm: ServiceSchedule.currentOdometerKm(bike: odometer?.km, fills: fills, services: records),
            now: now
        )
        let overdue = schedule.count { $0.status == .overdue }
        return GarageBox(title: "Service", destination: .service) {
            if let next = ServiceSchedule.next(in: schedule, now: now) {
                GarageHeadline(title: next.serviceName, status: ServiceText.status(next.status))
                if let due = ServiceText.nextDue(next) {
                    GarageLine(due)
                }
                GarageLine(overdue == 0 ? "Nothing overdue" : "\(overdue.formatted()) overdue")
            } else if schedule.isEmpty {
                GarageLine("Set how often each service is due to see when it is next due.")
            } else {
                GarageLine("Record a service to see when it is next due.")
            }
        }
    }

    private func documentsBox(_ records: [DocumentRecord], now: Date) -> some View {
        let active = records.filter { !$0.isArchived }.byExpiry()
        return GarageBox(title: "Documents", destination: .documents) {
            if let soonest = active.first {
                let days = DocumentExpiry.daysLeft(until: soonest.expiryDate, now: now)
                GarageHeadline(title: soonest.title, status: DocumentExpiry.status(daysLeft: days).title)
                GarageLine(DocumentExpiry.text(daysLeft: days))
                GarageLine("Expiry date \(FuelText.date(soonest.expiryDate))")
            } else {
                GarageLine("Add your PUC and insurance to see when they expire.")
            }
        }
    }

    private func costsBox(_ costs: CostsSummary) -> some View {
        GarageBox(title: "Costs", destination: .costs) {
            if costs.hasData {
                GarageNumber(value: FuelText.money(costs.total, code: currencyCode), caption: "Total spent")
                GarageLine("This year \(FuelText.money(costs.thisYear, code: currencyCode))")
            } else {
                GarageLine("No costs yet")
            }
        }
    }

    private var odometer: OdometerReading? {
        FuelOdometer.reading(
            status: bikeService?.status ?? .disconnected,
            lastKnown: lastKnownBike?.value(for: bikeSource),
            connection: connection?.state
        )
    }
}

// The bike itself: its name, the owner's photo when there is one, and the last odometer it sent.
private struct GarageBikeBox: View {
    let odometer: OdometerReading?
    let now: Date

    @Query private var bikes: [Bike]
    @ScaledMetric(relativeTo: .title) private var photoSize: CGFloat = 96

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 16) {
                details
                Spacer(minLength: 0)
                photo
            }
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                photo
                details
            }
        }
        .kestrelBox(glow: .bottom)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(bikes.displayName)
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(BikeStatusBox.odometerText(odometer?.km))
                        .font(.kestrelBoxNumber(size: 32))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("km")
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                }
                Text("Odometer")
                    .font(.kestrelCaption)
                    .foregroundStyle(Color.boneSecondary)
                Text(odometer.map { FuelText.odometerCaption(.bike($0), now: now) } ?? "Not read from the bike yet")
                    .font(.kestrelCaption)
                    .foregroundStyle(Color.boneSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var photo: some View {
        if let data = bikes.lazy.compactMap(\.photo).first, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: photoSize, height: photoSize)
                .clipShape(RoundedRectangle(cornerRadius: KestrelRadius.tile, style: .continuous))
                .accessibilityLabel("Bike photo")
        }
    }
}

struct GarageTitle: View {
    let title: String
    let isDemo: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            if isDemo {
                GarageLine("Demo data. Changes are not kept after Kestrel quits.")
            }
        }
    }
}

private struct GarageBox<Content: View>: View {
    let title: String
    let destination: GarageDestination
    @ViewBuilder let content: Content

    var body: some View {
        NavigationLink(value: destination) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title)
                        .font(.kestrelDetailTitle)
                        .textCase(.uppercase)
                        .minimumScaleFactor(0.5)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.kestrelMeta.weight(.semibold))
                        .foregroundStyle(Color.boneTertiary)
                        .accessibilityHidden(true)
                }
                content
            }
            .multilineTextAlignment(.leading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .kestrelBox()
            .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous))
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }
}

private struct GarageNumber: View {
    let value: String
    var unit: String?
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.kestrelBoxNumber(size: 32))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if let unit {
                    Text(unit)
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                }
            }
            Text(caption)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
        }
    }
}

// A name with its status chip, which moves below the name when they do not fit side by side.
struct GarageHeadline: View {
    let title: String
    let status: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) {
                name
                    .lineLimit(1)
                Spacer(minLength: 8)
                chip
            }
            VStack(alignment: .leading, spacing: 8) {
                name
                chip
            }
        }
    }

    private var name: some View {
        Text(title)
            .font(.kestrelLabelEmphasized)
    }

    @ViewBuilder
    private var chip: some View {
        if let status {
            Chip(cornerRadius: KestrelRadius.listRow) {
                Text(status)
                    .font(.kestrelCaption)
            }
        }
    }
}

struct GarageLine: View {
    let text: String
    var isEmphasised = false

    init(_ text: String, isEmphasised: Bool = false) {
        self.text = text
        self.isEmphasised = isEmphasised
    }

    var body: some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(isEmphasised ? Color.bone : Color.boneSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
#Preview("Garage", traits: .seededData) {
    GarageScreen(opened: .constant(nil))
        .preferredColorScheme(.dark)
}
#endif
