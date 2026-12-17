import FuelKit
import SwiftData
import SwiftUI

struct DocumentsView: View {
    private struct NewDocument: Identifiable {
        let kind: DocumentKind

        var id: DocumentKind { kind }
    }

    let isDemo: Bool

    @Query(sort: [SortDescriptor(\BikeDocument.expiryDate), SortDescriptor(\BikeDocument.createdAt)])
    private var documents: [BikeDocument]

    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode

    @State private var newDocument: NewDocument?
    @State private var isShowingArchived = false

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                    GarageTitle(title: "Documents", isDemo: isDemo)
                    AdaptiveBoxes {
                        prompt(.puc, title: "Add PUC expiry")
                        prompt(.insurance, title: "Add insurance expiry")
                        ForEach(active) { document in
                            row(document, now: context.date)
                        }
                    }
                    if !archived.isEmpty {
                        archivedSection(now: context.date)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .safeAreaInset(edge: .bottom) {
            if !addsFromToolbar {
                Button("Add document", action: addOther)
                    .buttonStyle(.kestrelLight)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if addsFromToolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Add document", systemImage: "plus", action: addOther)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                let export = DocumentCSVExport(documents: documents.map(\.record), currencyCode: currencyCode, isDemo: isDemo)
                Menu {
                    Section("Document numbers, providers and scans are left out.") {
                        ShareLink(item: export, preview: SharePreview(export.fileName)) {
                            Label("Export documents list (CSV)", systemImage: "tablecells")
                        }
                    }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(documents.isEmpty)
            }
        }
        .sheet(item: $newDocument) { new in
            DocumentSheet(document: nil, kind: new.kind, isDemo: isDemo)
        }
    }

    // In landscape and at accessibility text sizes the button would cover much of the list.
    private var addsFromToolbar: Bool {
        verticalSizeClass == .compact || dynamicTypeSize.isAccessibilitySize
    }

    private var active: [BikeDocument] {
        documents.filter { !$0.isArchived }
    }

    // The latest to have expired comes first.
    private var archived: [BikeDocument] {
        documents.filter(\.isArchived).reversed()
    }

    private func addOther() {
        newDocument = NewDocument(kind: .custom)
    }

    @ViewBuilder
    private func prompt(_ kind: DocumentKind, title: String) -> some View {
        if !active.contains(where: { $0.kind == kind }) {
            Button {
                newDocument = NewDocument(kind: kind)
            } label: {
                HStack {
                    Text(title)
                        .font(.kestrelLabelEmphasized)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "plus")
                        .accessibilityHidden(true)
                }
                .settingsRowHeight()
                .frame(maxHeight: .infinity)
                .kestrelBox(cornerRadius: KestrelRadius.listRow)
                .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.listRow, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func row(_ document: BikeDocument, now: Date) -> some View {
        NavigationLink(value: GarageDestination.document(document.id)) {
            DocumentRow(record: document.record, now: now)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func archivedSection(now: Date) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .smooth) {
                isShowingArchived.toggle()
            }
        } label: {
            HStack {
                Text("Archived")
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .font(.kestrelMeta.weight(.semibold))
                    .foregroundStyle(Color.boneTertiary)
                    .rotationEffect(.degrees(isShowingArchived ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .settingsRowHeight()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isShowingArchived ? "Expanded" : "Collapsed")
        if isShowingArchived {
            AdaptiveBoxes {
                ForEach(archived) { document in
                    row(document, now: now)
                }
            }
            .transition(.opacity)
        }
    }
}

struct DocumentRow: View {
    let record: DocumentRecord
    let now: Date

    var body: some View {
        let days = DocumentExpiry.daysLeft(until: record.expiryDate, now: now)
        VStack(alignment: .leading, spacing: 8) {
            GarageHeadline(title: record.title, status: DocumentExpiry.status(daysLeft: days).title)
            Text(DocumentExpiry.text(daysLeft: days))
                .font(.kestrelSecondaryLabel)
            GarageLine("Expiry date \(FuelText.date(record.expiryDate))")
        }
        .multilineTextAlignment(.leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .kestrelBox(cornerRadius: KestrelRadius.listRow)
        .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.listRow, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

#Preview("Documents") {
    if let container = try? ModelContainer.kestrelInMemory() {
        NavigationStack {
            DocumentsView(isDemo: false)
        }
        .modelContainer(container)
        .preferredColorScheme(.dark)
        .onAppear {
            let day: TimeInterval = 86_400
            container.mainContext.insert(BikeDocument(kind: .insurance, expiryDate: .now + 200 * day, cost: 1000))
            container.mainContext.insert(BikeDocument(kind: .puc, expiryDate: .now + 12 * day))
            container.mainContext.insert(BikeDocument(kind: .custom, customName: "Test permit", expiryDate: .now - 3 * day))
        }
    }
}
