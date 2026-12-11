import FuelKit
import SwiftData
import SwiftUI

// Importing fuel and service history from another app's CSV file: columns, options, preview, then the result.
// Nothing is saved before the rider confirms, and the file itself is never kept.
struct FuelImportSheet: View {
    private enum Step: Hashable {
        case options
        case preview
        case result
    }

    let table: CSVTable
    let fills: [FuelFillRecord]
    let services: [ServiceLogRecord]
    let currencyCode: String
    let onImported: (UUID) -> Void
    let onUndone: (UUID) -> Void

    @State private var path: [Step] = []
    @State private var mapping: ImportMapping
    @State private var detection: ImportDetection?
    @State private var detectedFor: ImportMapping?
    @State private var options = ImportOptions()
    @State private var plan: ImportPlan?
    @State private var plannedFor: PlanInput?
    @State private var saveTask: Task<Void, Never>?
    @State private var result: FuelImportResult?
    @State private var isUndone = false
    @State private var isConfirmingUndo = false
    @State private var failure: String?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private struct PlanInput: Equatable {
        var mapping: ImportMapping
        var options: ImportOptions
    }

    private static let previewRowCount = 5
    private static let listedProblemLimit = 100

    init(
        table: CSVTable,
        fills: [FuelFillRecord],
        services: [ServiceLogRecord],
        currencyCode: String,
        onImported: @escaping (UUID) -> Void,
        onUndone: @escaping (UUID) -> Void
    ) {
        self.table = table
        self.fills = fills
        self.services = services
        self.currencyCode = currencyCode
        self.onImported = onImported
        self.onUndone = onUndone
        _mapping = State(initialValue: ImportMapping(header: table.header))
    }

    var body: some View {
        NavigationStack(path: $path) {
            page("Import") {
                columns
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Next") {
                        detectIfNeeded()
                        path.append(.options)
                    }
                }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .options:
                    page("Options") { optionsContent }
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Next") { path.append(.preview) }
                                    .disabled(!missingChoices.isEmpty)
                            }
                        }
                case .preview:
                    page("Preview") { preview }
                        .safeAreaInset(edge: .bottom) { importButton }
                        .task(id: PlanInput(mapping: mapping, options: options)) { await makePlan() }
                        .navigationBarBackButtonHidden(isSaving)
                case .result:
                    page(isUndone ? "Import undone" : "Imported") { resultContent }
                        .navigationBarBackButtonHidden(true)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { dismiss() }
                            }
                        }
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    // MARK: Columns

    private var columns: some View {
        Group {
            note("The file is read on this phone only. Nothing is uploaded, and nothing is kept apart from the records you import.")
            SettingsGroup("Columns") {
                ForEach(table.header.indices, id: \.self) { column in
                    columnRow(column)
                }
            }
            if !notImported.isEmpty {
                note("Not imported: \(notImported.joined(separator: ", "))")
            }
            SettingsGroup("First rows") {
                ForEach(table.rows.prefix(Self.previewRowCount), id: \.number) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Row \(row.number)")
                        Text(summary(of: row))
                            .font(.kestrelSecondaryLabel)
                            .foregroundStyle(Color.boneSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func columnRow(_ column: Int) -> some View {
        let name = header(column)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(name)
                Spacer(minLength: 8)
                Picker(name, selection: field(for: column)) {
                    Text("Ignore").tag(ImportField?.none)
                    ForEach(ImportField.allCases) { field in
                        Text(field.title).tag(ImportField?.some(field))
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
            .settingsRowHeight()
            if ImportVocabulary.isComputedColumn(table.header[column]) {
                note("Computed by the other app. Kestrel works out economy itself.")
            }
        }
    }

    private func field(for column: Int) -> Binding<ImportField?> {
        Binding {
            mapping.fields.indices.contains(column) ? mapping.fields[column] : nil
        } set: { field in
            mapping.set(field, forColumn: column)
        }
    }

    private func header(_ column: Int) -> String {
        let name = table.header[column]
        return name.isEmpty ? "Column \(column + 1)" : name
    }

    private var notImported: [String] {
        HistoryImport.notImportedColumns(table, mapping: mapping)
    }

    private func summary(of row: CSVRow) -> String {
        let cells = mapping.fields.enumerated().compactMap { column, field -> String? in
            guard let field else { return nil }
            let value = row[column]
            guard !value.isEmpty else { return nil }
            let short = value.count > ImportProblem.valueLimit ? String(value.prefix(ImportProblem.valueLimit)) + "..." : value
            return "\(field.title): \(short.replacingOccurrences(of: "\n", with: " "))"
        }
        return cells.isEmpty ? "Nothing in the chosen columns" : cells.joined(separator: " · ")
    }

    // MARK: Options

    private var optionsContent: some View {
        Group {
            if !mapping.has(.rowType) {
                SettingsGroup("This file holds") {
                    Picker("This file holds", selection: $options.fileKind) {
                        ForEach(ImportFileKind.allCases) { kind in
                            Text(kind.title).tag(ImportFileKind?.some(kind))
                        }
                    }
                    .pickerStyle(.segmented)
                    .settingsRowHeight()
                    note("No column gives each row's type, so say which this file holds.")
                }
            }
            SettingsGroup("Dates") {
                pickerRow("Date format", selection: $options.dateFormat) {
                    if options.dateFormat == nil {
                        Text("Choose").tag(ImportDateFormat?.none)
                    }
                    ForEach(ImportDateFormat.allCases) { format in
                        Text(format.title).tag(ImportDateFormat?.some(format))
                    }
                }
                if detection?.isDateFormatAmbiguous ?? false {
                    note("The dates in this file fit both day first and month first. Choose the one the other app used.")
                }
                pickerRow("Time format", selection: $options.timeFormat) {
                    ForEach(ImportTimeFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
            }
            SettingsGroup("Numbers and units") {
                pickerRow("Numbers", selection: $options.decimalMark) {
                    ForEach(ImportDecimalMark.allCases) { mark in
                        Text(mark.title).tag(mark)
                    }
                }
                pickerRow("Odometer", selection: $options.odometerUnit) {
                    ForEach(OdometerUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                pickerRow("Volume", selection: $options.volumeUnit) {
                    ForEach(VolumeUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                note("Miles and gallons are converted to kilometres and litres.")
            }
            if let vehicles = detection?.vehicles, vehicles.count > 1 {
                SettingsGroup("Vehicle") {
                    pickerRow("Import", selection: $options.vehicle) {
                        Text("All vehicles").tag(String?.none)
                        ForEach(vehicles, id: \.self) { vehicle in
                            Text(vehicle).tag(String?.some(vehicle))
                        }
                    }
                    note("The vehicle name only chooses rows. It is not saved.")
                }
            }
            ForEach(missingChoices, id: \.self) { line in
                note(line, isEmphasised: true)
            }
        }
    }

    private func pickerRow<Value: Hashable, Options: View>(
        _ title: String,
        selection: Binding<Value>,
        @ViewBuilder options: () -> Options
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 8)
            Picker(title, selection: selection, content: options)
                .pickerStyle(.menu)
                .labelsHidden()
        }
        .settingsRowHeight()
    }

    private var missingChoices: [String] {
        HistoryImport.missingChoices(mapping: mapping, options: options)
    }

    private func detectIfNeeded() {
        guard detectedFor != mapping else { return }
        let found = HistoryImport.detect(table, mapping: mapping)
        detection = found
        let kind = options.fileKind
        options = found.options
        if !mapping.has(.rowType) {
            options.fileKind = kind
        }
        detectedFor = mapping
    }

    // MARK: Preview

    @ViewBuilder
    private var preview: some View {
        if let plan, plannedFor == PlanInput(mapping: mapping, options: options) {
            SettingsGroup("Will be imported") {
                countRow("Fill-ups", plan.fills.count)
                countRow("Service entries", plan.services.count)
                if let range = plan.dateRange {
                    SettingsRow("Dates") {
                        Text("\(FuelText.date(range.lowerBound)) to \(FuelText.date(range.upperBound))")
                    }
                }
                if let range = plan.odometerRange {
                    SettingsRow("Odometer") {
                        Text("\(FuelText.distance(range.lowerBound)) to \(FuelText.distance(range.upperBound)) km")
                    }
                }
                note("Amounts are read as plain numbers in \(currencyCode), the currency set in Settings. Currency symbols in the file are ignored.")
            }
            SettingsGroup("Left out") {
                countRow("Already in your log", plan.duplicateFills + plan.duplicateServices)
                countRow("Rows skipped", plan.skipped.count)
                if plan.otherTypeRows > 0 {
                    countRow("Other row types", plan.otherTypeRows)
                }
                if plan.otherVehicleRows > 0 {
                    countRow("Other vehicles", plan.otherVehicleRows)
                }
                if !plan.notImportedColumns.isEmpty {
                    note("Not imported: \(plan.notImportedColumns.joined(separator: ", "))")
                }
                note("Records already in your log are never changed.")
            }
            if !plan.skipped.isEmpty {
                problems("Skipped rows", plan.skipped)
            }
            if !plan.warnings.isEmpty {
                problems("Imported, check these", plan.warnings)
                note("Kestrel leaves a tank whose odometer goes backwards out of the economy figures.")
            }
            if !plan.isEmpty {
                Text("First rows")
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .padding(.top, 12)
                    .accessibilityAddTraits(.isHeader)
                ForEach(plan.fills.prefix(3)) { fill in
                    FuelFillRow(fill: fill, tank: nil, currencyCode: currencyCode)
                }
                ForEach(plan.services.prefix(3)) { service in
                    ServiceRecordRow(record: service, currencyCode: currencyCode)
                }
            }
            if let failure {
                note(failure, isEmphasised: true)
            }
        } else {
            ProgressView("Reading the file")
                .frame(maxWidth: .infinity)
                .padding(.top, 24)
        }
    }

    private func countRow(_ title: String, _ count: Int) -> some View {
        SettingsRow(title) {
            Text(count.formatted())
        }
    }

    private func problems(_ title: String, _ problems: [ImportProblem]) -> some View {
        SettingsGroup(title) {
            ForEach(problems.prefix(Self.listedProblemLimit)) { problem in
                Text(line(for: problem))
                    .font(.kestrelSecondaryLabel)
                    .padding(.vertical, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if problems.count > Self.listedProblemLimit {
                note("And \((problems.count - Self.listedProblemLimit).formatted()) more.")
            }
        }
    }

    private func line(for problem: ImportProblem) -> String {
        let value = problem.value.map { " (\($0.replacingOccurrences(of: "\n", with: " ")))" } ?? ""
        return "Row \(problem.row): \(problem.reason)\(value)"
    }

    private var importButton: some View {
        VStack(spacing: 8) {
            if isSaving {
                ProgressView("Importing")
                Button("Cancel import") {
                    saveTask?.cancel()
                }
                .buttonStyle(.kestrelLight)
            } else {
                Button(importTitle) {
                    startImport()
                }
                .buttonStyle(.kestrelLight)
                .disabled(plan?.isEmpty ?? true || plannedFor != PlanInput(mapping: mapping, options: options))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var importTitle: String {
        guard let plan, !plan.isEmpty else { return "Nothing to import" }
        return "Import \(FuelText.count(plan.fills.count + plan.services.count, "record", "records"))"
    }

    private var isSaving: Bool {
        saveTask != nil
    }

    private func makePlan() async {
        let input = PlanInput(mapping: mapping, options: options)
        guard plannedFor != input else { return }
        let made = await FuelHistoryFile.plan(table, mapping: mapping, options: options, existingFills: fills, existingServices: services)
        guard !Task.isCancelled else { return }
        plan = made
        plannedFor = input
    }

    private func startImport() {
        guard let plan, !plan.isEmpty, saveTask == nil else { return }
        failure = nil
        let saver = FuelHistorySaver(modelContainer: modelContext.container)
        saveTask = Task {
            do {
                let saved = try await saver.save(plan)
                result = saved
                onImported(saved.batchID)
                path.append(.result)
            } catch is CancellationError {
                failure = "Import cancelled. Nothing was saved."
            } catch {
                failure = "The import could not be saved. Nothing was saved."
            }
            saveTask = nil
        }
    }

    // MARK: Result

    @ViewBuilder
    private var resultContent: some View {
        if let result {
            SettingsGroup(isUndone ? "Removed" : "Added") {
                countRow("Fill-ups", result.fills)
                countRow("Service entries", result.services)
            }
            if let plan, !isUndone {
                SettingsGroup("Left out") {
                    countRow("Already in your log", plan.duplicateFills + plan.duplicateServices)
                    countRow("Rows skipped", plan.skipped.count)
                }
                note("Compare the economy and range with your old app. If something looks wrong, undo this import, change the options and import again.")
            }
            VStack(spacing: 0) {
                ActionRow(isUndone ? "Import undone" : "Undo this import") {
                    isConfirmingUndo = true
                }
                .disabled(isUndone)
                .confirmationDialog("Undo this import?", isPresented: $isConfirmingUndo, titleVisibility: .visible) {
                    Button("Undo this import", role: .destructive) { undo(result) }
                } message: {
                    Text("Removes the \(FuelText.count(result.fills, "fill-up", "fill-ups")) and \(FuelText.count(result.services, "service entry", "service entries")) this import added. Nothing else changes.")
                }
            }
            .font(.kestrelLabel)
            .kestrelBox()
            .padding(.top, 12)
            if let failure {
                note(failure, isEmphasised: true)
            }
        }
    }

    private func undo(_ result: FuelImportResult) {
        let saver = FuelHistorySaver(modelContainer: modelContext.container)
        Task {
            do {
                let removed = try await saver.undo(batchID: result.batchID)
                self.result = removed
                isUndone = true
                failure = nil
                onUndone(result.batchID)
            } catch {
                failure = "The import could not be undone."
            }
        }
    }

    // MARK: Layout

    private func page<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                Text(title)
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                    .accessibilityAddTraits(.isHeader)
                content()
            }
            .padding(16)
        }
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func note(_ text: String, isEmphasised: Bool = false) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(isEmphasised ? Color.bone : Color.boneSecondary)
            .padding(.vertical, 6)
            .fixedSize(horizontal: false, vertical: true)
    }
}
