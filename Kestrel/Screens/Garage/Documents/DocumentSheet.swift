import FuelKit
import SwiftData
import SwiftUI

// The toolbar and layout shared by the document sheets.
struct DocumentForm<Content: View>: View {
    let title: String
    let isDemo: Bool
    let failure: String?
    let isValid: Bool
    let save: () -> Void
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    Text(title)
                        .font(.kestrelDetailTitle)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.bone)
                        .accessibilityAddTraits(.isHeader)
                    if isDemo {
                        GarageLine("Demo data: this is not kept after Kestrel quits.")
                    }
                    AdaptiveBoxes {
                        content
                    }
                    if let failure {
                        GarageLine(failure, isEmphasised: true)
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
                    Button("Save", action: save)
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
}

// A date the rider has to choose: Kestrel suggests none.
struct DocumentDateRow: View {
    let title: String
    @Binding var date: Date?
    var isOptional = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let chosen = date {
            let picker = DatePicker(title, selection: Binding { chosen } set: { date = $0 }, displayedComponents: .date)
            // At accessibility text sizes the picker leaves no room for a label beside it.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .accessibilityHidden(true)
                    picker
                        .labelsHidden()
                }
                .settingsRowHeight()
            } else {
                picker
                    .settingsRowHeight()
            }
            if isOptional {
                ActionRow("Remove \(title.lowercased())") { date = nil }
            }
        } else {
            Button {
                date = .now
            } label: {
                SettingsRow(title) {
                    Text(isOptional ? "Optional" : "Choose")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// A cost typed as text, empty when there is none.
struct DocumentCostRow: View {
    @Binding var text: String

    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode

    var body: some View {
        FuelNumberRow(title: "Cost", text: $text, unit: currencyCode, prompt: "Optional")
        if !Self.isValid(text) {
            GarageLine("Enter the amount as a number above zero, or leave it empty.", isEmphasised: true)
                .padding(.vertical, 6)
        }
    }

    static func isValid(_ text: String) -> Bool {
        text.isEmpty || FuelEntry.positive(text) != nil
    }
}

struct DocumentNotesRow: View {
    @Binding var text: String

    var body: some View {
        TextField("Notes (optional)", text: $text, axis: .vertical)
            .lineLimit(1...5)
            .settingsRowHeight()
    }
}

struct DocumentSheet: View {
    // Nil while adding a new document.
    let document: BikeDocument?
    let isDemo: Bool

    @Environment(\.isDemoMode) private var isDemoMode

    @State private var kind: DocumentKind
    @State private var customName: String
    @State private var expiryDate: Date?
    @State private var issueDate: Date?
    @State private var referenceNumber: String
    @State private var provider: String
    @State private var cost: String
    @State private var notes: String
    @State private var remindersEnabled: Bool
    @State private var failure: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(NotificationService.self) private var notifications: NotificationService?
    @Environment(GarageReminderService.self) private var garageReminders: GarageReminderService?

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    init(document: BikeDocument?, kind: DocumentKind = .custom, isDemo: Bool) {
        self.document = document
        self.isDemo = isDemo
        _kind = State(initialValue: document?.kind ?? kind)
        _customName = State(initialValue: document?.customName ?? "")
        _expiryDate = State(initialValue: document?.expiryDate)
        _issueDate = State(initialValue: document?.issueDate)
        _referenceNumber = State(initialValue: document?.referenceNumber ?? "")
        _provider = State(initialValue: document?.provider ?? "")
        _cost = State(initialValue: document?.cost.map { FuelText.editable($0, places: 2) } ?? "")
        _notes = State(initialValue: document?.notes ?? "")
        _remindersEnabled = State(initialValue: document?.remindersEnabled ?? true)
    }

    var body: some View {
        DocumentForm(
            title: document == nil ? "Add document" : "Edit document",
            isDemo: isDemo,
            failure: failure,
            isValid: isValid,
            save: save
        ) {
            SettingsGroup("Kind") {
                Picker("Kind", selection: $kind) {
                    Text("PUC").tag(DocumentKind.puc)
                    Text("Insurance").tag(DocumentKind.insurance)
                    Text("Other").tag(DocumentKind.custom)
                }
                .pickerStyle(.segmented)
                .settingsRowHeight()
                .sensoryFeedback(trigger: kind) { _, _ in
                    isHapticsEnabled ? .selection : nil
                }
                if kind == .custom {
                    TextField("Name, such as Licence or Registration", text: $customName, axis: .vertical)
                        .settingsRowHeight()
                }
            }
            SettingsGroup("Dates") {
                DocumentDateRow(title: "Expiry date", date: $expiryDate)
                DocumentDateRow(title: "Issue date", date: $issueDate, isOptional: true)
            }
            SettingsGroup("Details") {
                TextField("Reference number (optional)", text: $referenceNumber, axis: .vertical)
                    .autocorrectionDisabled()
                    .settingsRowHeight()
                TextField("Provider (optional)", text: $provider, axis: .vertical)
                    .settingsRowHeight()
                DocumentCostRow(text: $cost)
                DocumentNotesRow(text: $notes)
            }
            SettingsGroup("Reminders") {
                if isDemoMode {
                    DemoUnavailableRow(title: "Remind me")
                } else {
                    SettingsToggle("Remind me", isOn: $remindersEnabled)
                }
                GarageLine("At 9:00, 30 days, 7 days and 1 day before, and on the day it expires.")
                    .padding(.vertical, 6)
                if remindersEnabled {
                    permission
                }
            }
        }
        .task {
            await notifications?.refreshAuthorization()
        }
    }

    @ViewBuilder
    private var permission: some View {
        switch notifications?.authorization {
        case .notDetermined:
            ActionRow("Allow notifications") {
                Task { await notifications?.requestAuthorization() }
            }
        case .denied:
            GarageLine("Notifications are off for Kestrel in iOS Settings, so no reminder will be shown.", isEmphasised: true)
                .padding(.vertical, 6)
        case .allowed, nil:
            EmptyView()
        }
    }

    private var isValid: Bool {
        expiryDate != nil && DocumentCostRow.isValid(cost) && (kind != .custom || customName.trimmedOrNil != nil)
    }

    private func save() {
        guard let expiryDate else { return }
        let target = document ?? BikeDocument(bikeID: Bike.activeID(in: modelContext), kind: kind, expiryDate: expiryDate)
        target.kind = kind
        target.customName = kind == .custom ? customName.trimmedOrNil : nil
        target.expiryDate = DocumentExpiry.stored(expiryDate)
        target.issueDate = issueDate.map { DocumentExpiry.stored($0) }
        target.referenceNumber = referenceNumber.trimmedOrNil
        target.provider = provider.trimmedOrNil
        target.cost = FuelEntry.positive(cost)
        target.notes = notes.trimmedOrNil
        target.remindersEnabled = remindersEnabled && !isDemoMode
        if document == nil {
            modelContext.insert(target)
        }
        do {
            try modelContext.save()
            garageReminders?.documentChanged(target.id)
            dismiss()
        } catch {
            modelContext.rollback()
            failure = "The document could not be saved."
        }
    }
}

// The new period of a document. The old one is kept under Archived.
struct RenewDocumentSheet: View {
    let document: BikeDocument
    let isDemo: Bool
    let onRenewed: (UUID) -> Void

    @State private var expiryDate: Date?
    @State private var cost = ""
    @State private var notes = ""
    @State private var failure: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(GarageReminderService.self) private var garageReminders: GarageReminderService?

    var body: some View {
        DocumentForm(
            title: "Renew \(document.title)",
            isDemo: isDemo,
            failure: failure,
            isValid: expiryDate != nil && DocumentCostRow.isValid(cost),
            save: save
        ) {
            SettingsGroup("New period") {
                DocumentDateRow(title: "New expiry date", date: $expiryDate)
                GarageLine("The current one expires on \(FuelText.date(document.expiryDate)). It is kept under Archived with its scans.")
                    .padding(.vertical, 6)
            }
            SettingsGroup("Details") {
                DocumentCostRow(text: $cost)
                DocumentNotesRow(text: $notes)
            }
        }
    }

    private func save() {
        guard let expiryDate else { return }
        do {
            let renewed = try document.renew(
                expiryDate: DocumentExpiry.stored(expiryDate),
                cost: FuelEntry.positive(cost),
                notes: notes.trimmedOrNil,
                in: modelContext
            )
            garageReminders?.documentChanged(document.id)
            dismiss()
            onRenewed(renewed.id)
        } catch {
            failure = "The renewal could not be saved."
        }
    }
}

private extension String {
    var trimmedOrNil: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
