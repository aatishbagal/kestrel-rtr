import Foundation

// Which Kestrel field each file column becomes, by column position. Nil leaves a column out. A field is
// held by one column at most.
public struct ImportMapping: Hashable, Sendable {
    public var fields: [ImportField?]

    public init(fields: [ImportField?]) {
        self.fields = fields
    }

    // From the header text alone. The first column naming a field takes it.
    public init(header: [String]) {
        var taken: Set<ImportField> = []
        fields = header.map { text in
            guard let field = ImportVocabulary.field(forHeader: text), !taken.contains(field) else { return nil }
            taken.insert(field)
            return field
        }
    }

    public func column(of field: ImportField) -> Int? {
        fields.firstIndex { $0 == field }
    }

    public func has(_ field: ImportField) -> Bool {
        column(of: field) != nil
    }

    // Gives a column a field, taking it from any column that held it.
    public mutating func set(_ field: ImportField?, forColumn column: Int) {
        guard fields.indices.contains(column) else { return }
        if let field, let current = self.column(of: field) {
            fields[current] = nil
        }
        fields[column] = field
    }
}

public enum ImportFileKind: String, CaseIterable, Hashable, Sendable, Identifiable {
    case fuel
    case service

    public var id: Self { self }

    public var title: String {
        switch self {
        case .fuel: "Fill-ups"
        case .service: "Service entries"
        }
    }
}

// How the cells are read. Detected from the file and editable before anything is imported.
public struct ImportOptions: Hashable, Sendable {
    // Nil until known: an ambiguous file is never guessed.
    public var dateFormat: ImportDateFormat?
    public var timeFormat: ImportTimeFormat
    public var decimalMark: ImportDecimalMark
    public var odometerUnit: OdometerUnit
    public var volumeUnit: VolumeUnit
    // Nil imports every vehicle.
    public var vehicle: String?
    // Used only when no column gives each row's type. Nil until the rider says.
    public var fileKind: ImportFileKind?

    public init(
        dateFormat: ImportDateFormat? = .iso,
        timeFormat: ImportTimeFormat = .twentyFourHour,
        decimalMark: ImportDecimalMark = .dot,
        odometerUnit: OdometerUnit = .kilometres,
        volumeUnit: VolumeUnit = .litres,
        vehicle: String? = nil,
        fileKind: ImportFileKind? = nil
    ) {
        self.dateFormat = dateFormat
        self.timeFormat = timeFormat
        self.decimalMark = decimalMark
        self.odometerUnit = odometerUnit
        self.volumeUnit = volumeUnit
        self.vehicle = vehicle
        self.fileKind = fileKind
    }
}

public struct ImportDetection: Hashable, Sendable {
    public var options: ImportOptions
    // Distinct values of the vehicle column, the most frequent first.
    public var vehicles: [String]
    public var isDateFormatAmbiguous: Bool
}

// A row left out, or a row imported with something worth checking, and why.
public struct ImportProblem: Hashable, Sendable, Identifiable {
    public var row: Int
    public var reason: String
    // The cell that failed, shortened. Never the whole row.
    public var value: String?

    public var id: String { "\(row) \(reason)" }

    public static let valueLimit = 24

    init(row: Int, reason: String, value: String? = nil) {
        self.row = row
        self.reason = reason
        self.value = value.map { $0.count > Self.valueLimit ? String($0.prefix(Self.valueLimit)) + "..." : $0 }
    }
}

// Everything an import would do, worked out before anything is saved.
public struct ImportPlan: Hashable, Sendable {
    // New records only, oldest first.
    public var fills: [FuelFillRecord]
    public var services: [ServiceLogRecord]
    public var duplicateFills: Int
    public var duplicateServices: Int
    public var skipped: [ImportProblem]
    public var warnings: [ImportProblem]
    // Rows whose type is neither fuel nor service.
    public var otherTypeRows: Int
    // Rows of a vehicle that was not chosen.
    public var otherVehicleRows: Int
    public var dateRange: ClosedRange<Date>?
    public var odometerRange: ClosedRange<Double>?
    // The file's own header names of the columns left out.
    public var notImportedColumns: [String]

    public var isEmpty: Bool {
        fills.isEmpty && services.isEmpty
    }
}

// Reads fuel and service history from another app's CSV export. Pure: it never saves, logs or keeps the file.
public enum HistoryImport {
    // Larger files are refused before they are read.
    public static let maximumFileBytes = 5_000_000

    // Within these, two values count as the same when matching duplicates.
    static let odometerToleranceKm = 0.05
    static let volumeToleranceLitres = 0.0005

    public static func detect(_ table: CSVTable, mapping: ImportMapping) -> ImportDetection {
        var options = ImportOptions()
        let dateCells = cells(of: .date, in: table, mapping: mapping)
        let timeCells = cells(of: .time, in: table, mapping: mapping)
        let format = dateFormat(of: dateCells)
        options.dateFormat = format
        let hasMeridiem = (dateCells + timeCells).contains { cell in
            let lowered = cell.lowercased().replacingOccurrences(of: ".", with: "")
            return lowered.hasSuffix("am") || lowered.hasSuffix("pm")
        }
        options.timeFormat = hasMeridiem ? .twelveHour : .twentyFourHour
        options.decimalMark = decimalMark(of: [.odometer, .volume, .pricePerUnit, .totalCost].flatMap { cells(of: $0, in: table, mapping: mapping) })

        if let column = mapping.column(of: .odometer), table.header.indices.contains(column), ImportVocabulary.isMilesHeader(table.header[column]) {
            options.odometerUnit = .miles
        }
        let volumeHeaders = [ImportField.volume, .pricePerUnit].compactMap(mapping.column(of:)).filter(table.header.indices.contains).map { table.header[$0] }
        options.volumeUnit = volumeHeaders.lazy.compactMap(ImportVocabulary.gallonKind(inHeader:)).first ?? .litres

        let vehicles = vehicles(in: table, mapping: mapping)
        options.vehicle = vehicles.count > 1 ? vehicles.first : nil
        if !mapping.has(.rowType) {
            options.fileKind = nil
        }
        return ImportDetection(options: options, vehicles: vehicles, isDateFormatAmbiguous: format == nil && !dateCells.isEmpty)
    }

    // What still has to be chosen before the import can be planned. Empty when ready.
    public static func missingChoices(mapping: ImportMapping, options: ImportOptions) -> [String] {
        var missing: [String] = []
        if !mapping.has(.date) { missing.append("Choose the date column.") }
        if !mapping.has(.odometer) { missing.append("Choose the odometer column.") }
        if !mapping.has(.rowType), options.fileKind == nil {
            missing.append("Say whether the file holds fill-ups or service entries.")
        }
        let mayHoldFuel = mapping.has(.rowType) || options.fileKind == .fuel
        if mayHoldFuel, !mapping.has(.volume) { missing.append("Choose the volume column.") }
        if !mapping.has(.rowType), options.fileKind == .service, !mapping.has(.serviceNames) {
            missing.append("Choose the service names column.")
        }
        if options.dateFormat == nil { missing.append("Choose the date format: the dates in this file could be read either way.") }
        return missing
    }

    // The column headers that will not be imported.
    public static func notImportedColumns(_ table: CSVTable, mapping: ImportMapping) -> [String] {
        table.header.indices.filter { column in
            !mapping.fields.indices.contains(column) || mapping.fields[column] == nil
        }.map { table.header[$0].isEmpty ? "Column \($0 + 1)" : table.header[$0] }
    }

    public static func plan(
        _ table: CSVTable,
        mapping: ImportMapping,
        options: ImportOptions,
        existingFills: [FuelFillRecord],
        existingServices: [ServiceLogRecord],
        importedAt: Date = .now,
        calendar: Calendar = .current
    ) -> ImportPlan {
        var fills: [(row: Int, record: FuelFillRecord)] = []
        var services: [(row: Int, record: ServiceLogRecord)] = []
        var skipped: [ImportProblem] = []
        var otherTypeRows = 0
        var otherVehicleRows = 0
        let dateFormat = options.dateFormat ?? .iso

        for (order, row) in table.rows.enumerated() {
            let kind: ImportFileKind?
            if mapping.has(.rowType) {
                let type = row[mapping.column(of: .rowType)].lowercased()
                kind = ImportVocabulary.fuelTypes.contains(type) ? .fuel : ImportVocabulary.serviceTypes.contains(type) ? .service : nil
            } else {
                kind = options.fileKind
            }
            guard let kind else {
                otherTypeRows += 1
                continue
            }
            if let vehicle = options.vehicle, mapping.has(.vehicle), row[mapping.column(of: .vehicle)] != vehicle {
                otherVehicleRows += 1
                continue
            }

            let dateText = row[mapping.column(of: .date)]
            guard !dateText.isEmpty else {
                skipped.append(ImportProblem(row: row.number, reason: "Date missing"))
                continue
            }
            let timeText = row[mapping.column(of: .time)]
            guard let date = ImportValues.date(dateText, time: timeText, format: dateFormat, timeFormat: options.timeFormat, calendar: calendar) else {
                let hasTime = mapping.has(.time) && !timeText.isEmpty
                skipped.append(ImportProblem(row: row.number, reason: "Date or time not read", value: hasTime ? "\(dateText) \(timeText)" : dateText))
                continue
            }

            let odometerText = row[mapping.column(of: .odometer)]
            let odometerKm: Double
            switch ImportValues.number(odometerText, decimalMark: options.decimalMark) {
            case .empty:
                skipped.append(ImportProblem(row: row.number, reason: "Odometer missing"))
                continue
            case .negative:
                skipped.append(ImportProblem(row: row.number, reason: "Odometer below zero", value: odometerText))
                continue
            case .unreadable:
                skipped.append(ImportProblem(row: row.number, reason: "Odometer not read", value: odometerText))
                continue
            case .value(let value):
                odometerKm = options.odometerUnit.kilometres(value)
            }

            let totalText = row[mapping.column(of: .totalCost)]
            var totalCost: Double?
            switch ImportValues.number(totalText, decimalMark: options.decimalMark) {
            case .empty:
                totalCost = nil
            case .negative:
                skipped.append(ImportProblem(row: row.number, reason: "Total cost below zero", value: totalText))
                continue
            case .unreadable:
                skipped.append(ImportProblem(row: row.number, reason: "Total cost not read", value: totalText))
                continue
            case .value(let value):
                totalCost = value > 0 ? value : nil
            }

            let notes = optionalText(row[mapping.column(of: .notes)])
            // Keeps rows that share a date in the order the file lists them.
            let createdAt = importedAt.addingTimeInterval(Double(order) / 1000)

            switch kind {
            case .fuel:
                let volumeText = row[mapping.column(of: .volume)]
                let volume: Double
                switch ImportValues.number(volumeText, decimalMark: options.decimalMark) {
                case .empty:
                    skipped.append(ImportProblem(row: row.number, reason: "Volume missing"))
                    continue
                case .negative, .value(0):
                    skipped.append(ImportProblem(row: row.number, reason: "Volume not above zero", value: volumeText))
                    continue
                case .unreadable:
                    skipped.append(ImportProblem(row: row.number, reason: "Volume not read", value: volumeText))
                    continue
                case .value(let value):
                    volume = value
                }
                if totalCost == nil, case .value(let price) = ImportValues.number(row[mapping.column(of: .pricePerUnit)], decimalMark: options.decimalMark), price > 0 {
                    totalCost = FuelEntry.totalCost(pricePerLitre: price, litres: volume)
                }

                var isFullTank = true
                var missedPreviousFill = false
                if mapping.has(.fillType) {
                    let text = row[mapping.column(of: .fillType)]
                    guard let type = ImportValues.fillType(text) else {
                        skipped.append(ImportProblem(row: row.number, reason: "Fill type not read", value: text))
                        continue
                    }
                    (isFullTank, missedPreviousFill) = type
                }
                if mapping.has(.partialFill) {
                    let text = row[mapping.column(of: .partialFill)]
                    guard let isPartial = ImportValues.flag(text) else {
                        skipped.append(ImportProblem(row: row.number, reason: "Partial fill not read", value: text))
                        continue
                    }
                    isFullTank = isFullTank && !isPartial
                }
                if mapping.has(.missedFill) {
                    let text = row[mapping.column(of: .missedFill)]
                    guard let missed = ImportValues.flag(text) else {
                        skipped.append(ImportProblem(row: row.number, reason: "Missed fill not read", value: text))
                        continue
                    }
                    missedPreviousFill = missedPreviousFill || missed
                }
                fills.append((row.number, FuelFillRecord(
                    date: date,
                    createdAt: createdAt,
                    litres: options.volumeUnit.litres(volume),
                    totalCost: totalCost,
                    odometerKm: odometerKm,
                    isFullTank: isFullTank,
                    missedPreviousFill: missedPreviousFill,
                    brand: optionalText(row[mapping.column(of: .brand)]),
                    notes: notes
                )))
            case .service:
                let names = ServiceNames.parseList(row[mapping.column(of: .serviceNames)])
                guard !names.isEmpty else {
                    skipped.append(ImportProblem(row: row.number, reason: "No service names"))
                    continue
                }
                services.append((row.number, ServiceLogRecord(
                    date: date,
                    createdAt: createdAt,
                    odometerKm: odometerKm,
                    totalCost: totalCost,
                    serviceNames: names,
                    notes: notes
                )))
            }
        }

        let sortedFills = fills.sorted { ($0.record.date, $0.record.createdAt) < ($1.record.date, $1.record.createdAt) }
        let sortedServices = services.sorted { ($0.record.date, $0.record.createdAt) < ($1.record.date, $1.record.createdAt) }
        let warnings = (backwardsOdometers(sortedFills.map { ($0.row, $0.record.odometerKm) })
            + backwardsOdometers(sortedServices.map { ($0.row, $0.record.odometerKm) }))
            .sorted { $0.row < $1.row }

        // Records are grouped by minute or by day, so each new one is compared with only a few.
        var fillsByMinute = Dictionary(grouping: existingFills) { minute($0.date) }
        var keptFills: [FuelFillRecord] = []
        var duplicateFills = 0
        for (_, fill) in sortedFills {
            let key = minute(fill.date)
            if fillsByMinute[key, default: []].contains(where: { isDuplicate(fill, $0) }) {
                duplicateFills += 1
            } else {
                keptFills.append(fill)
                fillsByMinute[key, default: []].append(fill)
            }
        }
        var servicesByDay = Dictionary(grouping: existingServices) { calendar.startOfDay(for: $0.date) }
        var keptServices: [ServiceLogRecord] = []
        var duplicateServices = 0
        for (_, service) in sortedServices {
            let key = calendar.startOfDay(for: service.date)
            if servicesByDay[key, default: []].contains(where: { isDuplicate(service, $0, calendar: calendar) }) {
                duplicateServices += 1
            } else {
                keptServices.append(service)
                servicesByDay[key, default: []].append(service)
            }
        }

        let dates = keptFills.map(\.date) + keptServices.map(\.date)
        let odometers = keptFills.map(\.odometerKm) + keptServices.map(\.odometerKm)
        return ImportPlan(
            fills: keptFills,
            services: keptServices,
            duplicateFills: duplicateFills,
            duplicateServices: duplicateServices,
            skipped: skipped,
            warnings: warnings,
            otherTypeRows: otherTypeRows,
            otherVehicleRows: otherVehicleRows,
            dateRange: dates.min().flatMap { low in dates.max().map { low...$0 } },
            odometerRange: odometers.min().flatMap { low in odometers.max().map { low...$0 } },
            notImportedColumns: notImportedColumns(table, mapping: mapping)
        )
    }

    // Same minute, odometer and volume.
    public static func isDuplicate(_ lhs: FuelFillRecord, _ rhs: FuelFillRecord) -> Bool {
        minute(lhs.date) == minute(rhs.date)
            && abs(lhs.odometerKm - rhs.odometerKm) < odometerToleranceKm
            && abs(lhs.litres - rhs.litres) < volumeToleranceLitres
    }

    // Same day, odometer and set of names, whatever their order or case.
    public static func isDuplicate(_ lhs: ServiceLogRecord, _ rhs: ServiceLogRecord, calendar: Calendar = .current) -> Bool {
        calendar.isDate(lhs.date, inSameDayAs: rhs.date)
            && abs(lhs.odometerKm - rhs.odometerKm) < odometerToleranceKm
            && nameSet(lhs) == nameSet(rhs)
    }

    private static func nameSet(_ record: ServiceLogRecord) -> Set<String> {
        Set(record.serviceNames.map { ServiceNames.canonical($0).lowercased() })
    }

    private static func minute(_ date: Date) -> Int {
        Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down))
    }

    // An odometer below the entry before it is imported, with a warning: the economy figures already leave such
    // a tank out.
    private static func backwardsOdometers(_ entries: [(row: Int, km: Double)]) -> [ImportProblem] {
        zip(entries, entries.dropFirst()).compactMap { previous, entry in
            entry.km < previous.km
                ? ImportProblem(row: entry.row, reason: "Odometer below the entry before it", value: FuelCSV.decimal(entry.km, places: 1))
                : nil
        }
    }

    private static func optionalText(_ text: String) -> String? {
        text.isEmpty ? nil : text
    }

    private static func cells(of field: ImportField, in table: CSVTable, mapping: ImportMapping) -> [String] {
        guard let column = mapping.column(of: field) else { return [] }
        return table.rows.map { $0[column] }.filter { !$0.isEmpty }
    }

    // Year first when most dates start with a four-digit year. Otherwise a first part above 12 means day
    // first and a second part above 12 means month first. Nil when the dates fit both or neither.
    static func dateFormat(of cells: [String]) -> ImportDateFormat? {
        guard !cells.isEmpty else { return .iso }
        var yearFirst = 0
        var dayFirst = false
        var monthFirst = false
        for cell in cells {
            let datePart = cell.prefix { !$0.isWhitespace && $0 != "T" }
            let parts = datePart.split { $0 == "-" || $0 == "/" || $0 == "." }.map(String.init)
            guard parts.count == 3 else { continue }
            if parts[0].count == 4 {
                yearFirst += 1
                continue
            }
            if let first = Int(parts[0]), first > 12 { dayFirst = true }
            if let second = Int(parts[1]), second > 12 { monthFirst = true }
        }
        if yearFirst * 2 > cells.count { return .iso }
        if dayFirst != monthFirst { return dayFirst ? .dayFirst : .monthFirst }
        return nil
    }

    // The decimal mark the numbers in the file use. A cell with both marks settles it; a mark seen twice in one
    // cell is grouping; a single mark followed by other than three digits is a decimal mark. Dot otherwise.
    static func decimalMark(of cells: [String]) -> ImportDecimalMark {
        var dotVotes = 0
        var commaVotes = 0
        for cell in cells {
            let marks = cell.filter { $0 == "." || $0 == "," }
            guard let lastMark = marks.last else { continue }
            if marks.contains("."), marks.contains(",") {
                if lastMark == "." { dotVotes += 3 } else { commaVotes += 3 }
                continue
            }
            if marks.count > 1 {
                if lastMark == "," { dotVotes += 2 } else { commaVotes += 2 }
                continue
            }
            guard let index = cell.lastIndex(of: lastMark) else { continue }
            let digitsAfter = cell[cell.index(after: index)...].prefix(while: \.isASCIIDigit).count
            if digitsAfter != 3 {
                if lastMark == "." { dotVotes += 1 } else { commaVotes += 1 }
            }
        }
        return commaVotes > dotVotes ? .comma : .dot
    }

    private static func vehicles(in table: CSVTable, mapping: ImportMapping) -> [String] {
        let counts = cells(of: .vehicle, in: table, mapping: mapping).reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }
}
