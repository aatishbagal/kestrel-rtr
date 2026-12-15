import FuelKit
import SwiftData
import SwiftUI

nonisolated enum ServiceText {
    static func interval(_ interval: ServiceInterval?) -> String {
        guard let interval, interval.isSet else { return "Not set" }
        let parts = [
            interval.everyKm.flatMap { $0 > 0 ? "\($0.formatted()) km" : nil },
            interval.everyMonths.flatMap { $0 > 0 ? ($0 == 1 ? "1 month" : "\($0.formatted()) months") : nil },
        ].compactMap(\.self)
        return "Every " + parts.joined(separator: " or ")
    }

    static func lastDone(_ due: ServiceDue) -> String {
        guard let date = due.lastDoneDate, let km = due.lastDoneKm else { return "Not logged yet" }
        return "Last done \(FuelText.date(date)) at \(FuelText.distance(km)) km"
    }

    static func nextDue(_ due: ServiceDue) -> String? {
        let parts = [
            due.nextDueKm.map { "\(FuelText.distance($0)) km" },
            due.nextDueDate.map(FuelText.date),
        ].compactMap(\.self)
        guard !parts.isEmpty else { return nil }
        return "Next due at " + parts.joined(separator: " or ")
    }

    static func status(_ status: ServiceDueStatus?) -> String? {
        switch status {
        case .dueSoon: "Due soon"
        case .overdue: "Overdue"
        case .ok, nil: nil
        }
    }

    // Whole kilometres or months typed in a field. Nil when empty, not a whole number or not above zero.
    static func whole(_ text: String) -> Int? {
        Int(text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0 > 0 ? $0 : nil }
    }
}

// One service's last and next dates, with a chip when it is due soon or overdue.
struct ServiceDueRow: View {
    let due: ServiceDue

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center) {
                Text(due.serviceName)
                    .font(.kestrelLabel)
                Spacer(minLength: 8)
                if let status = ServiceText.status(due.status) {
                    Chip(cornerRadius: KestrelRadius.listRow) {
                        Text(status)
                            .font(.kestrelCaption)
                    }
                }
            }
            Text(ServiceText.lastDone(due))
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
            if let next = ServiceText.nextDue(due) {
                Text(next)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

// The services with an interval, the most pressing first, and the row that opens the interval editor.
struct ServiceScheduleBox: View {
    let schedule: [ServiceDue]
    let records: [ServiceLogRecord]
    let currentOdometerKm: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if schedule.isEmpty {
                Text("Set how often each service is due to see when it is next due.")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .padding(.vertical, 6)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(schedule) { due in
                    ServiceDueRow(due: due)
                }
            }
            NavigationRow("Service intervals") {
                ServiceIntervalsView(records: records, currentOdometerKm: currentOdometerKm)
            }
        }
        .font(.kestrelLabel)
        .kestrelBox()
    }
}

// Every service name, with its interval. Tapping one edits it.
struct ServiceIntervalsView: View {
    let records: [ServiceLogRecord]
    let currentOdometerKm: Double?

    @Query private var settings: [ServiceIntervalSetting]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                Text("Service intervals")
                    .font(.kestrelScreenTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .accessibilityAddTraits(.isHeader)
                Text("Kestrel has no intervals of its own. Use the ones in your service book; leave a service empty to not track it.")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsGroup("Services") {
                    ForEach(names, id: \.self) { name in
                        NavigationLink {
                            ServiceIntervalEditor(name: name, records: records, currentOdometerKm: currentOdometerKm)
                        } label: {
                            SettingsRow(name) {
                                HStack(spacing: 8) {
                                    Text(ServiceText.interval(setting(for: name)?.interval))
                                    Image(systemName: "chevron.right")
                                        .font(.kestrelMeta.weight(.semibold))
                                        .foregroundStyle(Color.boneTertiary)
                                        .accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
    }

    // The presets, then the rider's own names, from entries and from intervals set before.
    private var names: [String] {
        let custom = (records.flatMap(\.serviceNames) + settings.map(\.serviceName))
            .filter { !$0.isEmpty && !ServiceNames.isPreset($0) }
        return ServiceNames.presets + custom.reduce(into: [String]()) { unique, name in
            if !unique.contains(where: { ServiceNames.matches($0, name) }) {
                unique.append(name)
            }
        }
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func setting(for name: String) -> ServiceIntervalSetting? {
        settings.first { ServiceNames.matches($0.serviceName, name) }
    }
}

struct ServiceIntervalEditor: View {
    let name: String
    let records: [ServiceLogRecord]
    let currentOdometerKm: Double?

    @Query private var settings: [ServiceIntervalSetting]
    @Environment(\.modelContext) private var modelContext

    @State private var kmText = ""
    @State private var monthsText = ""
    @State private var failure: String?
    @FocusState private var isKmFocused: Bool
    @FocusState private var isMonthsFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                Text(name)
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .accessibilityAddTraits(.isHeader)
                SettingsGroup("Interval") {
                    FuelNumberRow(title: "Every", text: $kmText, unit: "km", prompt: "Not set", isFocused: $isKmFocused)
                    if !kmText.isEmpty, ServiceText.whole(kmText) == nil {
                        note("Enter whole kilometres above zero, or leave it empty.", isEmphasised: true)
                    }
                    FuelNumberRow(title: "Every", text: $monthsText, unit: "months", prompt: "Not set", isFocused: $isMonthsFocused)
                    if !monthsText.isEmpty, ServiceText.whole(monthsText) == nil {
                        note("Enter whole months above zero, or leave it empty.", isEmphasised: true)
                    }
                    note("Whichever comes first. Both are optional.")
                }
                SettingsGroup("Status") {
                    ServiceDueRow(due: due)
                }
                if let failure {
                    note(failure, isEmphasised: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            kmText = setting?.everyKm.map(String.init) ?? ""
            monthsText = setting?.everyMonths.map(String.init) ?? ""
        }
        .onChange(of: kmText) { store() }
        .onChange(of: monthsText) { store() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if isKmFocused || isMonthsFocused {
                    Spacer()
                    Button("Done") {
                        isKmFocused = false
                        isMonthsFocused = false
                    }
                }
            }
        }
    }

    private var setting: ServiceIntervalSetting? {
        settings.first { ServiceNames.matches($0.serviceName, name) }
    }

    private var due: ServiceDue {
        ServiceSchedule.due(
            for: name,
            records: records,
            interval: ServiceInterval(serviceName: name, everyKm: ServiceText.whole(kmText), everyMonths: ServiceText.whole(monthsText)),
            currentOdometerKm: currentOdometerKm,
            now: .now
        )
    }

    // Empty fields clear that part. Text that is not a whole number leaves the stored value as it was.
    private func store() {
        let km = kmText.isEmpty ? nil : ServiceText.whole(kmText)
        let months = monthsText.isEmpty ? nil : ServiceText.whole(monthsText)
        guard kmText.isEmpty || km != nil, monthsText.isEmpty || months != nil else { return }
        let target = setting ?? ServiceIntervalSetting(serviceName: name)
        guard target.everyKm != km || target.everyMonths != months || setting == nil else { return }
        if setting == nil {
            guard km != nil || months != nil else { return }
            target.bikeID = Bike.activeID(in: modelContext)
            modelContext.insert(target)
        }
        target.everyKm = km
        target.everyMonths = months
        do {
            try modelContext.save()
            failure = nil
        } catch {
            modelContext.rollback()
            failure = "The interval could not be saved."
        }
    }

    private func note(_ text: String, isEmphasised: Bool = false) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(isEmphasised ? Color.bone : Color.boneSecondary)
            .padding(.vertical, 6)
            .fixedSize(horizontal: false, vertical: true)
    }
}
