import FuelKit
import SwiftData
import SwiftUI

struct DocumentDetailView: View {
    let isDemo: Bool
    let onRenewed: (UUID) -> Void

    @Query private var matches: [BikeDocument]

    init(id: UUID, isDemo: Bool, onRenewed: @escaping (UUID) -> Void) {
        self.isDemo = isDemo
        self.onRenewed = onRenewed
        _matches = Query(filter: #Predicate<BikeDocument> { $0.id == id })
    }

    var body: some View {
        // Gone when it was deleted here or on another device, or when an old reminder is tapped.
        if let document = matches.first {
            DocumentDetailContent(document: document, isDemo: isDemo, onRenewed: onRenewed)
        } else {
            ContentUnavailableView("This document is no longer in Kestrel", systemImage: "doc")
                .foregroundStyle(Color.bone, Color.boneSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.background)
        }
    }
}

private struct DocumentDetailContent: View {
    let document: BikeDocument
    let isDemo: Bool
    let onRenewed: (UUID) -> Void

    @Query private var documents: [BikeDocument]

    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode

    @State private var isEditing = false
    @State private var isRenewing = false
    @State private var isConfirmingDelete = false
    @State private var failure: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(GarageReminderService.self) private var garageReminders: GarageReminderService?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                Text(document.title)
                    .font(.kestrelScreenTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .minimumScaleFactor(0.5)
                    .accessibilityAddTraits(.isHeader)
                TimelineView(.everyMinute) { context in
                    status(now: context.date)
                }
                AdaptiveBoxes {
                    details
                    DocumentAttachmentsSection(document: document)
                }
                if let failure {
                    GarageLine(failure, isEmphasised: true)
                }
                actions
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { isEditing = true }
            }
        }
        .sheet(isPresented: $isEditing) {
            DocumentSheet(document: document, isDemo: isDemo)
        }
        .sheet(isPresented: $isRenewing) {
            RenewDocumentSheet(document: document, isDemo: isDemo, onRenewed: onRenewed)
        }
    }

    private func status(now: Date) -> some View {
        let days = DocumentExpiry.daysLeft(until: document.expiryDate, now: now)
        return VStack(alignment: .leading, spacing: 8) {
            GarageHeadline(title: DocumentExpiry.text(daysLeft: days), status: DocumentExpiry.status(daysLeft: days).title)
            GarageLine("Expiry date \(FuelText.date(document.expiryDate))")
            if document.isArchived {
                GarageLine("Archived when it was renewed.")
            }
        }
        .kestrelBox(glow: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private var details: some View {
        SettingsGroup("Details") {
            detail("Issue date", document.issueDate.map(FuelText.date))
            detail("Reference number", document.referenceNumber)
            detail("Provider", document.provider)
            detail("Cost", document.cost.map { FuelText.money($0, code: currencyCode) })
            detail("Reminders", document.isArchived || !document.remindersEnabled ? "Off" : "On")
            if let notes = document.notes {
                GarageLine(notes)
                    .textSelection(.enabled)
                    .padding(.vertical, 6)
            }
            if let previous = documents.first(where: { $0.id == document.renewedFromID }) {
                NavigationLink(value: GarageDestination.document(previous.id)) {
                    SettingsRow("Renewed from") {
                        HStack(spacing: 8) {
                            Text(FuelText.date(previous.expiryDate))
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

    // The value moves below its title when they do not fit on one line.
    private func detail(_ title: String, _ value: String?) -> some View {
        let value = Text(value ?? "—")
            .foregroundStyle(Color.boneSecondary)
            .textSelection(.enabled)
        return ViewThatFits(in: .horizontal) {
            HStack {
                Text(title)
                Spacer(minLength: 8)
                value
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                value
            }
            .padding(.vertical, 6)
        }
        .settingsRowHeight()
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        AdaptiveBoxes {
            if !document.isArchived {
                Button("Renew") { isRenewing = true }
                    .buttonStyle(.kestrelLight)
            }
            Button("Delete") { isConfirmingDelete = true }
                .buttonStyle(.kestrelDark)
                .confirmationDialog("Delete \(document.title)?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                    Button("Delete document", role: .destructive, action: delete)
                } message: {
                    Text("Its details and scans are deleted from this iPhone and your iCloud. This cannot be undone.")
                }
        }
        .padding(.top, 12)
    }

    private func delete() {
        let id = document.id
        modelContext.delete(document)
        do {
            try modelContext.save()
            garageReminders?.documentChanged(id)
            dismiss()
        } catch {
            modelContext.rollback()
            failure = "The document could not be deleted."
        }
    }
}
