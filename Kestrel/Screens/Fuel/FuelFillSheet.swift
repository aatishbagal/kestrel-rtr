import FuelKit
import SwiftData
import SwiftUI
import UIKit

struct FuelFillSheet: View {
    enum PriceEntry: String, CaseIterable, Identifiable {
        case total = "Total cost"
        case perLitre = "Price per litre"

        var id: Self { self }
    }

    // Nil while adding a new fill-up.
    let fill: FuelFill?
    let fills: [FuelFillRecord]
    let suggestion: OdometerSuggestion?
    let currencyCode: String
    let isDemo: Bool

    @State private var date: Date
    @State private var litres: String
    @State private var priceEntry = PriceEntry.total
    @State private var price: String
    @State private var odometer: String
    @State private var isFullTank: Bool
    @State private var missedPreviousFill: Bool
    @State private var brand: String
    @State private var notes: String
    @State private var isConfirmingOdometer = false
    @State private var isConfirmingDelete = false
    @State private var failure: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    init(fill: FuelFill?, fills: [FuelFillRecord], suggestion: OdometerSuggestion?, currencyCode: String, isDemo: Bool) {
        self.fill = fill
        self.fills = fills
        self.suggestion = suggestion
        self.currencyCode = currencyCode
        self.isDemo = isDemo
        _date = State(initialValue: fill?.date ?? .now)
        _litres = State(initialValue: fill.map { FuelText.editable($0.litres, places: 3) } ?? "")
        _price = State(initialValue: fill?.totalCost.map { FuelText.editable($0, places: 2) } ?? "")
        let km = fill?.odometerKm ?? suggestion?.km
        _odometer = State(initialValue: km.map { FuelText.editable($0, places: 1) } ?? "")
        _isFullTank = State(initialValue: fill?.isFullTank ?? true)
        _missedPreviousFill = State(initialValue: fill?.missedPreviousFill ?? false)
        _brand = State(initialValue: fill?.brand ?? "")
        _notes = State(initialValue: fill?.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    Text(fill == nil ? "Add fill-up" : "Edit fill-up")
                        .font(.kestrelDetailTitle)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.bone)
                        .accessibilityAddTraits(.isHeader)
                    if isDemo {
                        note("Demo data: this is not kept after Kestrel quits.")
                    }
                    amount
                    distance
                    tank
                    details
                    if let failure {
                        note(failure, isEmphasised: true)
                    }
                    if fill != nil {
                        delete
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.background)
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Save this odometer?", isPresented: $isConfirmingOdometer, titleVisibility: .visible) {
                Button("Save anyway") { save() }
            } message: {
                Text("It is below the previous fill-up's. Kestrel leaves that tank out of the economy figures.")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { requestSave() }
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

    private var amount: some View {
        SettingsGroup("Fuel") {
            DatePicker("Date", selection: $date, in: ...Date.now)
                .settingsRowHeight()
            FuelNumberRow(title: "Litres", text: $litres, unit: "L", prompt: "0")
            if !litres.isEmpty, litresValue == nil {
                note("Enter the litres as a number above zero.", isEmphasised: true)
            }
            Picker("Price entered as", selection: $priceEntry) {
                ForEach(PriceEntry.allCases) { entry in
                    Text(entry.rawValue).tag(entry)
                }
            }
            .pickerStyle(.segmented)
            .settingsRowHeight()
            .onChange(of: priceEntry) { _, entry in
                convertPrice(to: entry)
            }
            FuelNumberRow(title: priceEntry.rawValue, text: $price, unit: currencyCode, prompt: "Optional")
            if !price.isEmpty, priceValue == nil {
                note("Enter the amount as a number above zero, or leave it empty.", isEmphasised: true)
            }
            SettingsRow(priceEntry == .total ? "Price per litre" : "Total cost") {
                Text(FuelText.money(derivedPrice, code: currencyCode))
            }
        }
    }

    private var distance: some View {
        SettingsGroup("Odometer") {
            FuelNumberRow(title: "Odometer", text: $odometer, unit: "km", prompt: "0")
            if fill == nil, let suggestion, odometer == FuelText.editable(suggestion.km, places: 1) {
                note(FuelText.odometerCaption(suggestion, now: .now))
            }
            if !odometer.isEmpty, odometerValue == nil {
                note("Enter the odometer as a number above zero.", isEmphasised: true)
            } else if isBelowPrevious, let previous {
                note("Below the previous fill-up's \(FuelText.distance(previous.odometerKm)) km.", isEmphasised: true)
            }
        }
    }

    private var tank: some View {
        SettingsGroup("Tank") {
            SettingsToggle("Full tank", isOn: $isFullTank)
            note("Economy is measured from one full tank to the next.")
            SettingsToggle("Missed previous fill-up", isOn: $missedPreviousFill)
            note("Turn on if you filled up since the last entry and did not log it.")
        }
    }

    private var details: some View {
        SettingsGroup("Details") {
            TextField("Brand (optional)", text: $brand)
                .settingsRowHeight()
            TextField("Notes (optional)", text: $notes, axis: .vertical)
                .lineLimit(1...5)
                .settingsRowHeight()
        }
    }

    private var delete: some View {
        VStack(spacing: 0) {
            ActionRow("Delete fill-up") {
                isConfirmingDelete = true
            }
            .confirmationDialog("Delete this fill-up?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete fill-up", role: .destructive) { remove() }
            } message: {
                Text("This cannot be undone.")
            }
        }
        .font(.kestrelLabel)
        .kestrelBox()
        .padding(.top, 12)
    }

    private func note(_ text: String, isEmphasised: Bool = false) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(isEmphasised ? Color.bone : Color.boneSecondary)
            .padding(.vertical, 6)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var litresValue: Double? { FuelEntry.positive(litres) }
    private var priceValue: Double? { FuelEntry.positive(price) }
    private var odometerValue: Double? { FuelEntry.positive(odometer) }

    private var isValid: Bool {
        litresValue != nil && odometerValue != nil && (price.isEmpty || priceValue != nil)
    }

    private var totalCost: Double? {
        guard let priceValue else { return nil }
        switch priceEntry {
        case .total: return priceValue
        case .perLitre: return litresValue.map { FuelEntry.totalCost(pricePerLitre: priceValue, litres: $0) }
        }
    }

    private var derivedPrice: Double? {
        switch priceEntry {
        case .total:
            guard let priceValue, let litresValue else { return nil }
            return priceValue / litresValue
        case .perLitre:
            return totalCost
        }
    }

    private func convertPrice(to entry: PriceEntry) {
        guard let priceValue, let litresValue else {
            price = ""
            return
        }
        price = switch entry {
        case .total: FuelText.editable(FuelEntry.totalCost(pricePerLitre: priceValue, litres: litresValue), places: 2)
        case .perLitre: FuelText.editable(priceValue / litresValue, places: 3)
        }
    }

    private var previous: FuelFillRecord? {
        FuelEntry.previousFill(before: date, in: fills, excluding: fill?.id)
    }

    private var isBelowPrevious: Bool {
        odometerValue.map { FuelEntry.isOdometerBelowPrevious($0, date: date, in: fills, excluding: fill?.id) } ?? false
    }

    private func requestSave() {
        if isBelowPrevious {
            isConfirmingOdometer = true
        } else {
            save()
        }
    }

    private func save() {
        guard let litresValue, let odometerValue else { return }
        let target = fill ?? FuelFill()
        target.date = date
        target.litres = litresValue
        target.totalCost = totalCost
        target.odometerKm = odometerValue
        target.isFullTank = isFullTank
        target.missedPreviousFill = missedPreviousFill
        target.brand = trimmed(brand)
        target.notes = trimmed(notes)
        if fill == nil {
            target.bikeID = Bike.activeID(in: modelContext)
            modelContext.insert(target)
        }
        commit("The fill-up could not be saved.")
    }

    private func remove() {
        guard let fill else { return }
        modelContext.delete(fill)
        commit("The fill-up could not be deleted.")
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

    private func trimmed(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
