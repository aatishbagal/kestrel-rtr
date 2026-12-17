import FuelKit
import SwiftData
import SwiftUI
import UIKit

struct ServiceRecordSheet: View {
    // Nil while adding a new entry.
    let record: ServiceRecord?
    let suggestion: OdometerSuggestion?
    // The rider's own names from earlier entries, offered again.
    let customNames: [String]
    let currencyCode: String
    let isDemo: Bool

    @State private var date: Date
    @State private var odometer: String
    @State private var selected: [String]
    @State private var newName = ""
    @State private var addedNames: [String] = []
    @State private var cost: String
    @State private var notes: String
    @State private var isConfirmingDelete = false
    @State private var failure: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    init(record: ServiceRecord?, suggestion: OdometerSuggestion?, customNames: [String], currencyCode: String, isDemo: Bool) {
        self.record = record
        self.suggestion = suggestion
        self.customNames = customNames
        self.currencyCode = currencyCode
        self.isDemo = isDemo
        _date = State(initialValue: record?.date ?? .now)
        let km = record?.odometerKm ?? suggestion?.km
        _odometer = State(initialValue: km.map { FuelText.editable($0, places: 1) } ?? "")
        _selected = State(initialValue: record?.serviceNames ?? [])
        _cost = State(initialValue: record?.totalCost.map { FuelText.editable($0, places: 2) } ?? "")
        _notes = State(initialValue: record?.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    Text(record == nil ? "Add service" : "Edit service")
                        .font(.kestrelDetailTitle)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.bone)
                        .accessibilityAddTraits(.isHeader)
                    if isDemo {
                        note("Demo data: this is not kept after Kestrel quits.")
                    }
                    when
                    services
                    money
                    details
                    if let failure {
                        note(failure, isEmphasised: true)
                    }
                    if record != nil {
                        delete
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!isValid)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
        }
    }

    private var when: some View {
        SettingsGroup("Service") {
            DatePicker("Date", selection: $date, in: ...Date.now)
                .settingsRowHeight()
            FuelNumberRow(title: "Odometer", text: $odometer, unit: "km", prompt: "0")
            if record == nil, let suggestion, odometer == FuelText.editable(suggestion.km, places: 1) {
                note(FuelText.odometerCaption(suggestion, now: .now))
            }
            if !odometer.isEmpty, odometerValue == nil {
                note("Enter the odometer as a number above zero.", isEmphasised: true)
            }
        }
    }

    private var services: some View {
        SettingsGroup("Services") {
            ForEach(choices, id: \.self) { name in
                let isOn = selected.contains { ServiceNames.matches($0, name) }
                Button {
                    toggle(name)
                } label: {
                    SettingsRow(name) {
                        if isOn {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.bone)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            HStack(spacing: 8) {
                TextField("Your own service", text: $newName)
                    .submitLabel(.done)
                    .onSubmit(addName)
                Button("Add", action: addName)
                    .disabled(ServiceNames.tidy(newName).isEmpty)
            }
            .settingsRowHeight()
            if selected.isEmpty {
                note("Choose at least one service.")
            }
        }
    }

    private var money: some View {
        SettingsGroup("Cost") {
            FuelNumberRow(title: "Total cost", text: $cost, unit: currencyCode, prompt: "Optional")
            if !cost.isEmpty, costValue == nil {
                note("Enter the amount as a number above zero, or leave it empty.", isEmphasised: true)
            }
            note("One cost for everything done in this entry.")
        }
    }

    private var details: some View {
        SettingsGroup("Details") {
            TextField("Notes (optional)", text: $notes, axis: .vertical)
                .lineLimit(1...5)
                .settingsRowHeight()
        }
    }

    private var delete: some View {
        VStack(spacing: 0) {
            ActionRow("Delete service entry") {
                isConfirmingDelete = true
            }
            .confirmationDialog("Delete this service entry?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete service entry", role: .destructive) { remove() }
            } message: {
                Text("This cannot be undone.")
            }
        }
        .font(.kestrelLabel)
        .kestrelBox()
        .padding(.top, 12)
    }

    // The presets, then the rider's own names: from earlier entries, this entry and the ones just added.
    private var choices: [String] {
        let own = (customNames + selected + addedNames).filter { !ServiceNames.isPreset($0) }
        return ServiceNames.presets + own.reduce(into: [String]()) { unique, name in
            if !unique.contains(where: { ServiceNames.matches($0, name) }) {
                unique.append(name)
            }
        }
    }

    private func toggle(_ name: String) {
        if let index = selected.firstIndex(where: { ServiceNames.matches($0, name) }) {
            selected.remove(at: index)
        } else {
            selected.append(name)
        }
    }

    // Kept as typed, apart from outer and doubled spaces. A preset typed by hand selects the preset.
    private func addName() {
        let name = ServiceNames.canonical(newName)
        guard !name.isEmpty else { return }
        if !ServiceNames.isPreset(name), !addedNames.contains(where: { ServiceNames.matches($0, name) }) {
            addedNames.append(name)
        }
        if !selected.contains(where: { ServiceNames.matches($0, name) }) {
            selected.append(name)
        }
        newName = ""
    }

    private func note(_ text: String, isEmphasised: Bool = false) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(isEmphasised ? Color.bone : Color.boneSecondary)
            .padding(.vertical, 6)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var odometerValue: Double? { FuelEntry.positive(odometer) }
    private var costValue: Double? { FuelEntry.positive(cost) }

    private var isValid: Bool {
        odometerValue != nil && !selected.isEmpty && (cost.isEmpty || costValue != nil)
    }

    private func save() {
        guard let odometerValue, !selected.isEmpty else { return }
        let target = record ?? ServiceRecord()
        target.date = date
        target.odometerKm = odometerValue
        target.serviceNames = selected
        target.totalCost = costValue
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        target.notes = trimmed.isEmpty ? nil : trimmed
        if record == nil {
            target.bikeID = Bike.activeID(in: modelContext)
            modelContext.insert(target)
        }
        commit("The service entry could not be saved.")
    }

    private func remove() {
        guard let record else { return }
        modelContext.delete(record)
        commit("The service entry could not be deleted.")
    }

    private func commit(_ failureMessage: String) {
        do {
            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            failure = failureMessage
        }
    }
}
