import Foundation
import Testing
@testable import FuelKit

private let utc = TimeZone(secondsFromGMT: 0) ?? .gmt

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar
}

private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)) ?? .distantPast
}

// A file in the shape described for a common fuel-log export: every field quoted, fuel and service rows in
// one file, a computed economy column, money with a currency symbol and grouping. All values are invented.
private let sampleHeader = [
    "Type", "km/L", "Date", "Time", "Vehicle", "Odometer", "Filled Up", "Cost/Liter", "Liters", "Total Cost",
    "Octane", "Gas Brand", "Location", "Tags", "Payment Type", "Tire Pressure", "Notes", "Services",
]

private func sampleRow(
    _ type: String,
    date: String,
    time: String,
    odometer: String,
    filled: String = "",
    perLitre: String = "$0.00",
    litres: String = "0.00",
    total: String,
    brand: String = "",
    notes: String = "",
    services: String = "",
    vehicle: String = "Test Bike"
) -> [String] {
    [type, "0.0", date, time, vehicle, odometer, filled, perLitre, litres, total, "95", brand, "Somewhere", "", "Cash", "", notes, services]
}

private func quoted(_ rows: [[String]], lineEnd: String = "\n") -> String {
    rows.map { $0.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ",") }.joined(separator: lineEnd) + lineEnd
}

private let sampleRows = [
    sampleRow("Gas", date: "2030-01-21", time: "8:30 AM", odometer: "1,900", filled: "Full", perLitre: "$100.00", litres: "5.00", total: "$500.00", brand: "Brand A"),
    sampleRow("Gas", date: "2030-01-01", time: "7:00 PM", odometer: "1,000", filled: "Reset", perLitre: "$100.00", litres: "10.00", total: "$1,000.00", notes: "First fill"),
    sampleRow("Gas", date: "2030-01-11", time: "12:00 AM", odometer: "1,400", filled: "Full", perLitre: "$100.00", litres: "10.00", total: "$1,000.00"),
    sampleRow("Gas", date: "2030-01-16", time: "12:00 PM", odometer: "1,600", filled: "Partial", perLitre: "$100.00", litres: "5.00", total: "$500.00"),
    sampleRow("Service", date: "2030-01-20", time: "9:00 AM", odometer: "1,850", total: "$1,200.50", notes: "Line one\nLine two", services: "Engine Oil, Brake Pads, Front, Tire, Rear, Mirror, Left"),
    sampleRow("Service", date: "2030-01-20", time: "9:00 AM", odometer: "1,850", total: "$200.00", services: "Washing"),
    sampleRow("Note", date: "2030-01-22", time: "9:00 AM", odometer: "1,950", total: "$0.00"),
]

private func sampleTable() throws -> CSVTable {
    try #require(CSVTable.parse(quoted([sampleHeader] + sampleRows)))
}

private func plan(
    _ table: CSVTable,
    options: ((inout ImportOptions) -> Void)? = nil,
    fills: [FuelFillRecord] = [],
    services: [ServiceLogRecord] = []
) -> ImportPlan {
    let mapping = ImportMapping(header: table.header)
    var chosen = HistoryImport.detect(table, mapping: mapping).options
    options?(&chosen)
    return HistoryImport.plan(table, mapping: mapping, options: chosen, existingFills: fills, existingServices: services, calendar: calendar)
}

@Suite struct CSVParserTests {
    @Test func readsQuotesCommasAndLineBreaksInsideCells() throws {
        let table = try #require(CSVTable.parse("a,b,c\n\"one, two\",\"say \"\"hi\"\"\",\"line\nbreak\"\n"))
        #expect(table.delimiter == .comma)
        #expect(table.header == ["a", "b", "c"])
        #expect(table.rows.count == 1)
        #expect(table.rows[0].cells == ["one, two", "say \"hi\"", "line\nbreak"])
    }

    @Test func dropsTheByteOrderMarkAndReadsCRLF() throws {
        let text = "\u{FEFF}date,litres\r\n2030-01-01,10\r\n2030-01-02,11\r\n"
        let table = try #require(CSVTable.parse(text))
        #expect(table.header == ["date", "litres"])
        #expect(table.rows.map(\.cells) == [["2030-01-01", "10"], ["2030-01-02", "11"]])
        let fromBytes = try #require(CSVTable.decode(Data([0xEF, 0xBB, 0xBF]) + Data("date\r\n1\r\n".utf8)).flatMap { CSVTable.parse($0) })
        #expect(fromBytes.header == ["date"])
    }

    @Test func detectsSemicolonsAndTabs() throws {
        let semicolons = try #require(CSVTable.parse("date;litres;notes\n2030-01-01;10,5;\"a;b\"\n"))
        #expect(semicolons.delimiter == .semicolon)
        #expect(semicolons.rows[0].cells == ["2030-01-01", "10,5", "a;b"])
        let tabs = try #require(CSVTable.parse("date\tlitres\ttotal, cost\n2030-01-01\t10\t5\n"))
        #expect(tabs.delimiter == .tab)
        #expect(tabs.header == ["date", "litres", "total, cost"])
    }

    @Test func readsRaggedRowsWithoutFailing() throws {
        let table = try #require(CSVTable.parse("a,b,c\n1\n1,2,3,4,5\n\n,,\n7,8,9"))
        #expect(table.rows.count == 3)
        #expect(table.rows[0][1] == "")
        #expect(table.rows[0][nil] == "")
        #expect(table.rows[1].cells.count == 5)
        #expect(table.rows[2].cells == ["7", "8", "9"])
        // Rows are numbered as the file shows them, the header being row 1, blank rows counted.
        #expect(table.rows.map(\.number) == [2, 3, 6])
    }

    @Test func survivesAnUnclosedQuoteAndAnEmptyFile() throws {
        let table = try #require(CSVTable.parse("a,b\n1,\"open\n2,3"))
        #expect(table.endsInsideQuotes)
        #expect(table.rows[0].cells == ["1", "open\n2,3"])
        #expect(CSVTable.parse("") == nil)
        #expect(CSVTable.parse("\n\n  \n") == nil)
    }
}

@Suite struct ImportValueTests {
    @Test func readsNumbersWithGroupingSymbolsAndEitherDecimalMark() {
        #expect(ImportValues.number("1,211", decimalMark: .dot) == .value(1211))
        #expect(ImportValues.number("$1,200.60", decimalMark: .dot) == .value(1200.6))
        #expect(ImportValues.number("1.234,56", decimalMark: .comma) == .value(1234.56))
        #expect(ImportValues.number("12,5", decimalMark: .comma) == .value(12.5))
        #expect(ImportValues.number(" 1 234,5 € ", decimalMark: .comma) == .value(1234.5))
        #expect(ImportValues.number("Rs. 90.25", decimalMark: .dot) == .value(90.25))
        #expect(ImportValues.number("12 L", decimalMark: .dot) == .value(12))
        #expect(ImportValues.number("", decimalMark: .dot) == .empty)
        #expect(ImportValues.number("-5", decimalMark: .dot) == .negative)
        #expect(ImportValues.number("($5.00)", decimalMark: .dot) == .negative)
        #expect(ImportValues.number("n/a", decimalMark: .dot) == .unreadable)
        #expect(ImportValues.number("1.2.3", decimalMark: .dot) == .unreadable)
        #expect(ImportValues.number("1,5", decimalMark: .dot) == .value(15))
    }

    @Test func detectsTheDecimalMarkFromTheData() {
        #expect(HistoryImport.decimalMark(of: ["1,211", "$100.00", "5.00"]) == .dot)
        #expect(HistoryImport.decimalMark(of: ["1.211", "12,5", "1.234,50"]) == .comma)
        #expect(HistoryImport.decimalMark(of: ["1,211", "2,400"]) == .dot)
        #expect(HistoryImport.decimalMark(of: ["1.211.000"]) == .comma)
    }

    @Test func readsTwelveAndTwentyFourHourTimesWithMidnightAndNoon() throws {
        let midnight = try #require(ImportValues.time("12:00 AM", format: .twelveHour))
        #expect(midnight.hour == 0)
        let noon = try #require(ImportValues.time("12:00 PM", format: .twelveHour))
        #expect(noon.hour == 12)
        #expect(ImportValues.time("7:05 pm", format: .twelveHour)?.hour == 19)
        #expect(ImportValues.time("7:05PM", format: .twelveHour)?.minute == 5)
        #expect(ImportValues.time("7:05 p.m.", format: .twentyFourHour)?.hour == 19)
        #expect(ImportValues.time("00:00", format: .twentyFourHour)?.hour == 0)
        #expect(ImportValues.time("19:00:30", format: .twentyFourHour)?.second == 30)
        #expect(ImportValues.time("7:00", format: .twelveHour) == nil)
        #expect(ImportValues.time("13:00 PM", format: .twelveHour) == nil)
        #expect(ImportValues.time("24:00", format: .twentyFourHour) == nil)
        #expect(ImportValues.time("7", format: .twentyFourHour) == nil)
    }

    @Test func readsEachDateFormat() {
        func read(_ text: String, _ format: ImportDateFormat, time: String? = nil, timeFormat: ImportTimeFormat = .twentyFourHour) -> Date? {
            ImportValues.date(text, time: time, format: format, timeFormat: timeFormat, calendar: calendar)
        }
        #expect(read("2030-01-31", .iso) == at(2030, 1, 31))
        #expect(read("2030-01-31", .iso, time: "7:00 PM", timeFormat: .twelveHour) == at(2030, 1, 31, 19))
        #expect(read("2030-01-31 06:15", .iso) == at(2030, 1, 31, 6, 15))
        #expect(read("2030-01-31T19:00:00+05:30", .iso) == at(2030, 1, 31, 13, 30))
        #expect(read("31/01/2030", .dayFirst) == at(2030, 1, 31))
        #expect(read("31.01.30", .dayFirst) == at(2030, 1, 31))
        #expect(read("01/31/2030", .monthFirst) == at(2030, 1, 31))
        #expect(read("2030-02-30", .iso) == nil)
        #expect(read("31/01/2030", .monthFirst) == nil)
        #expect(read("31/01/2030", .iso) == nil)
        #expect(read("yesterday", .iso) == nil)
        #expect(read("2030-01-31", .iso, time: "25:00") == nil)
    }

    @Test func asksWhenTheDatesFitBothOrders() {
        #expect(HistoryImport.dateFormat(of: ["2030-01-05", "2030-02-05"]) == .iso)
        #expect(HistoryImport.dateFormat(of: ["05/06/2030", "07/08/2030"]) == nil)
        #expect(HistoryImport.dateFormat(of: ["05/06/2030", "13/08/2030"]) == .dayFirst)
        #expect(HistoryImport.dateFormat(of: ["05/06/2030", "08/13/2030"]) == .monthFirst)
        #expect(HistoryImport.dateFormat(of: ["13/06/2030", "08/13/2030"]) == nil)
    }

    @Test func convertsUnitsWithFixedFactors() {
        #expect(abs(OdometerUnit.miles.kilometres(100) - 160.9344) < 1e-9)
        #expect(OdometerUnit.kilometres.kilometres(100) == 100)
        #expect(VolumeUnit.usGallons.litres(1) == 3.785411784)
        #expect(abs(VolumeUnit.ukGallons.litres(2) - 9.09218) < 1e-9)
        #expect(VolumeUnit.litres.litres(5) == 5)
    }

    @Test func mapsFillTypesIncludingABreak() {
        func read(_ text: String) -> [Bool]? {
            ImportValues.fillType(text).map { [$0.isFullTank, $0.missedPreviousFill] }
        }
        #expect(read("Full") == [true, false])
        #expect(read("Partial") == [false, false])
        #expect(read("Reset") == [true, true])
        #expect(read("missed") == [true, true])
        #expect(read("true") == [true, false])
        #expect(read("0") == [false, false])
        #expect(read("") == [true, false])
        #expect(read("Sometimes") == nil)
    }
}

@Suite struct ImportMappingTests {
    @Test func detectsEachColumnFromTheHeader() throws {
        let table = try sampleTable()
        let mapping = ImportMapping(header: table.header)
        #expect(mapping.fields == [
            .rowType, nil, .date, .time, .vehicle, .odometer, .fillType, .pricePerUnit, .volume, .totalCost,
            nil, .brand, nil, nil, nil, nil, .notes, .serviceNames,
        ])
        #expect(HistoryImport.notImportedColumns(table, mapping: mapping) == ["km/L", "Octane", "Location", "Tags", "Payment Type", "Tire Pressure"])
    }

    @Test func detectsOptionsFromTheData() throws {
        let table = try sampleTable()
        let detection = HistoryImport.detect(table, mapping: ImportMapping(header: table.header))
        #expect(detection.options.dateFormat == .iso)
        #expect(detection.options.timeFormat == .twelveHour)
        #expect(detection.options.decimalMark == .dot)
        #expect(detection.options.odometerUnit == .kilometres)
        #expect(detection.options.volumeUnit == .litres)
        #expect(detection.vehicles == ["Test Bike"])
        #expect(detection.options.vehicle == nil)
        #expect(!detection.isDateFormatAmbiguous)
    }

    @Test func readsUnitsFromTheHeader() throws {
        let table = try #require(CSVTable.parse("Date,Odometer (mi),Gallons,Price/Gal\n2030-01-01,100,2,3\n"))
        let mapping = ImportMapping(header: table.header)
        #expect(mapping.fields == [.date, .odometer, .volume, .pricePerUnit])
        let options = HistoryImport.detect(table, mapping: mapping).options
        #expect(options.odometerUnit == .miles)
        #expect(options.volumeUnit == .usGallons)
    }

    @Test func givesAFieldToOneColumnOnly() {
        var mapping = ImportMapping(header: ["Date", "Notes", "Comments"])
        #expect(mapping.fields == [.date, .notes, nil])
        mapping.set(.notes, forColumn: 2)
        #expect(mapping.fields == [.date, nil, .notes])
        mapping.set(nil, forColumn: 0)
        #expect(!mapping.has(.date))
        mapping.set(.date, forColumn: 9)
        #expect(mapping.fields.count == 3)
    }

    @Test func asksForTheKindWithoutATypeColumn() throws {
        let table = try #require(CSVTable.parse("date,odometer,litres\n05/06/2030,100,5\n"))
        let mapping = ImportMapping(header: table.header)
        let detection = HistoryImport.detect(table, mapping: mapping)
        #expect(detection.options.fileKind == nil)
        #expect(detection.options.dateFormat == nil)
        #expect(detection.isDateFormatAmbiguous)
        let missing = HistoryImport.missingChoices(mapping: mapping, options: detection.options)
        #expect(missing.count == 2)
        var options = detection.options
        options.fileKind = .fuel
        options.dateFormat = .dayFirst
        #expect(HistoryImport.missingChoices(mapping: mapping, options: options).isEmpty)
        #expect(!HistoryImport.missingChoices(mapping: ImportMapping(header: ["date"]), options: options).isEmpty)
    }
}

@Suite struct ImportPlanTests {
    @Test func turnsFuelRowsIntoFillUpsAndServiceRowsIntoServiceRecords() throws {
        let plan = plan(try sampleTable())
        #expect(plan.fills.map(\.date) == [at(2030, 1, 1, 19), at(2030, 1, 11, 0), at(2030, 1, 16, 12), at(2030, 1, 21, 8, 30)])
        #expect(plan.fills.map(\.odometerKm) == [1000, 1400, 1600, 1900])
        #expect(plan.fills.map(\.litres) == [10, 10, 5, 5])
        #expect(plan.fills.map(\.totalCost) == [1000, 1000, 500, 500])
        #expect(plan.fills.map(\.isFullTank) == [true, true, false, true])
        #expect(plan.fills.map(\.missedPreviousFill) == [true, false, false, false])
        #expect(plan.fills.last?.brand == "Brand A")
        #expect(plan.fills.first?.notes == "First fill")

        #expect(plan.services.count == 2)
        #expect(plan.services[0].serviceNames == ["Engine oil", "Brake pads, front", "Tyre, rear", "Mirror, Left"])
        #expect(plan.services[0].totalCost == 1200.5)
        #expect(plan.services[0].notes == "Line one\nLine two")
        #expect(plan.services[1].serviceNames == ["Washing"])

        #expect(plan.otherTypeRows == 1)
        #expect(plan.skipped.isEmpty)
        #expect(plan.warnings.isEmpty)
        #expect(plan.duplicateFills == 0)
        #expect(plan.dateRange == at(2030, 1, 1, 19)...at(2030, 1, 21, 8, 30))
        #expect(plan.odometerRange == 1000...1900)

        // Kestrel's own economy: 400 km on 10 L, then 500 km on 5 + 5 L. The file's economy column is ignored.
        #expect(FuelStatistics(fills: plan.fills).tanks.map(\.kmPerLitre) == [40, 50])
    }

    @Test func aResetInTheMiddleBreaksTheHistory() throws {
        let rows = [
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "10", total: "$1,000"),
            sampleRow("Gas", date: "2030-01-05", time: "9:00 AM", odometer: "1,400", filled: "Full", litres: "10", total: "$1,000"),
            sampleRow("Gas", date: "2030-01-20", time: "9:00 AM", odometer: "2,400", filled: "Reset", litres: "10", total: "$1,000"),
            sampleRow("Gas", date: "2030-01-25", time: "9:00 AM", odometer: "2,900", filled: "Full", litres: "10", total: "$1,000"),
        ]
        let plan = plan(try #require(CSVTable.parse(quoted([sampleHeader] + rows))))
        // The tank that ends at the reset is not measured: a fill-up before it was not logged.
        #expect(FuelStatistics(fills: plan.fills).tanks.map(\.kmPerLitre) == [40, 50])
    }

    @Test func importsOnlyTheChosenVehicle() throws {
        let rows = [
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "10", total: "$1", vehicle: "Bike A"),
            sampleRow("Gas", date: "2030-01-02", time: "9:00 AM", odometer: "1,100", filled: "Full", litres: "10", total: "$1", vehicle: "Bike B"),
            sampleRow("Gas", date: "2030-01-03", time: "9:00 AM", odometer: "1,200", filled: "Full", litres: "10", total: "$1", vehicle: "Bike A"),
        ]
        let table = try #require(CSVTable.parse(quoted([sampleHeader] + rows)))
        let detection = HistoryImport.detect(table, mapping: ImportMapping(header: table.header))
        #expect(detection.vehicles == ["Bike A", "Bike B"])
        #expect(detection.options.vehicle == "Bike A")
        let chosen = plan(table)
        #expect(chosen.fills.count == 2)
        #expect(chosen.otherVehicleRows == 1)
        #expect(plan(table, options: { $0.vehicle = nil }).fills.count == 3)
    }

    @Test func skipsDuplicatesOfExistingRecordsAndChangesNothing() throws {
        let table = try sampleTable()
        let first = plan(table)
        let again = plan(table, fills: first.fills, services: first.services)
        #expect(again.isEmpty)
        #expect(again.duplicateFills == 4)
        #expect(again.duplicateServices == 2)

        // A different time on the same day is a different fill-up; a service is matched on its day.
        var moved = first.fills[0]
        moved.date = moved.date.addingTimeInterval(120)
        var sameDay = first.services[1]
        sameDay.date = sameDay.date.addingTimeInterval(3600)
        sameDay.serviceNames = ["washing"]
        let partly = plan(table, fills: [moved], services: [sameDay])
        #expect(partly.duplicateFills == 0)
        #expect(partly.duplicateServices == 1)
    }

    @Test func keepsTwoServiceRowsWithTheSameDateTimeAndOdometer() throws {
        let plan = plan(try sampleTable())
        #expect(plan.services.count == 2)
        #expect(plan.duplicateServices == 0)
    }

    @Test func skipsDuplicateRowsWithinTheFile() throws {
        let row = sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "10", total: "$1")
        let plan = plan(try #require(CSVTable.parse(quoted([sampleHeader, row, row]))))
        #expect(plan.fills.count == 1)
        #expect(plan.duplicateFills == 1)
    }

    @Test func reportsEachSkippedRowWithItsNumberAndReason() throws {
        let long = String(repeating: "9", count: 40)
        let rows = [
            sampleRow("Gas", date: "", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "10", total: "$1"),
            sampleRow("Gas", date: "someday", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "10", total: "$1"),
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "0.00", total: "$1"),
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "-5", filled: "Full", litres: "10", total: "$1"),
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "", filled: "Full", litres: "10", total: "$1"),
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "", total: "$1"),
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", filled: "Sometimes", litres: "10", total: "$1"),
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "\(long)x\(long)", filled: "Full", litres: "10", total: "$1"),
            sampleRow("Service", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", total: "$1"),
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "10", total: "-$1"),
        ]
        let plan = plan(try #require(CSVTable.parse(quoted([sampleHeader] + rows))))
        #expect(plan.isEmpty)
        #expect(plan.skipped.map(\.row) == Array(2...11))
        #expect(plan.skipped.map(\.reason) == [
            "Date missing",
            "Date or time not read",
            "Volume not above zero",
            "Odometer below zero",
            "Odometer missing",
            "Volume missing",
            "Fill type not read",
            "Odometer not read",
            "No service names",
            "Total cost below zero",
        ])
        #expect(plan.skipped[1].value == "someday 9:00 AM")
        #expect(plan.skipped[7].value == String(repeating: "9", count: 24) + "...")
    }

    @Test func warnsButImportsAnOdometerThatGoesBackwards() throws {
        let rows = [
            sampleRow("Gas", date: "2030-01-01", time: "9:00 AM", odometer: "1,000", filled: "Full", litres: "10", total: "$1"),
            sampleRow("Gas", date: "2030-01-10", time: "9:00 AM", odometer: "900", filled: "Full", litres: "10", total: "$1"),
            sampleRow("Gas", date: "2030-01-20", time: "9:00 AM", odometer: "1,500", filled: "Full", litres: "10", total: "$1"),
        ]
        let plan = plan(try #require(CSVTable.parse(quoted([sampleHeader] + rows))))
        #expect(plan.fills.count == 3)
        #expect(plan.warnings.map(\.row) == [3])
        #expect(plan.warnings.first?.value == "900")
    }

    @Test func convertsMilesAndGallonsAndUsesThePricePerUnitWhenNoTotalIsGiven() throws {
        let table = try #require(CSVTable.parse("Date,Odometer,Gallons,Price,Kind\n2030-01-01,100,2,4.5,x\n"))
        let mapping = ImportMapping(header: table.header)
        var options = HistoryImport.detect(table, mapping: mapping).options
        options.fileKind = .fuel
        options.odometerUnit = .miles
        let plan = HistoryImport.plan(table, mapping: mapping, options: options, existingFills: [], existingServices: [], calendar: calendar)
        // "Kind" reads as a row type column: "x" is neither fuel nor service.
        #expect(plan.otherTypeRows == 1)

        var withoutType = mapping
        withoutType.set(nil, forColumn: 4)
        let fuel = HistoryImport.plan(table, mapping: withoutType, options: options, existingFills: [], existingServices: [], calendar: calendar)
        let fill = try #require(fuel.fills.first)
        #expect(abs(fill.odometerKm - 160.9344) < 1e-9)
        #expect(fill.litres == 2 * VolumeUnit.litresPerUSGallon)
        #expect(fill.totalCost == 9)
    }

    @Test func sortsRowsThatShareADateInFileOrder() throws {
        let plan = plan(try sampleTable())
        #expect(plan.services[0].createdAt < plan.services[1].createdAt)
    }
}

@Suite struct ImportRoundTripTests {
    @Test func readsBackTheFuelExport() throws {
        let fills = [
            FuelFillRecord(date: at(2030, 1, 1, 8, 15), litres: 10.125, totalCost: 1012.5, odometerKm: 1000.5, brand: "Brand, with comma", notes: "Two\nlines"),
            FuelFillRecord(date: at(2030, 1, 9, 18), litres: 4, totalCost: nil, odometerKm: 1300, isFullTank: false),
            FuelFillRecord(date: at(2030, 1, 12, 7, 45, 30), litres: 9, totalCost: 900, odometerKm: 1700, missedPreviousFill: true, notes: "Say \"hi\""),
        ]
        let table = try #require(CSVTable.parse(FuelCSV.plain(fills, currencyCode: "XXX", timeZone: utc)))
        let mapping = ImportMapping(header: table.header)
        var options = HistoryImport.detect(table, mapping: mapping).options
        options.fileKind = .fuel
        #expect(HistoryImport.missingChoices(mapping: mapping, options: options).isEmpty)
        let plan = HistoryImport.plan(table, mapping: mapping, options: options, existingFills: [], existingServices: [], calendar: calendar)
        #expect(plan.skipped.isEmpty)
        #expect(plan.fills.count == 3)
        for (imported, original) in zip(plan.fills, fills) {
            #expect(imported.date == original.date)
            #expect(imported.litres == original.litres)
            #expect(imported.totalCost == original.totalCost)
            #expect(imported.odometerKm == original.odometerKm)
            #expect(imported.isFullTank == original.isFullTank)
            #expect(imported.missedPreviousFill == original.missedPreviousFill)
            #expect(imported.brand == original.brand)
            #expect(imported.notes == original.notes)
        }
        #expect(HistoryImport.notImportedColumns(table, mapping: mapping) == ["id", "currency", "created_at"])
    }

    @Test func readsBackTheServiceExport() throws {
        let records = [
            ServiceLogRecord(date: at(2030, 2, 1, 10), odometerKm: 2000, totalCost: 1500.75, serviceNames: ["Engine oil", "Brake pads, front", "Own part, left side"], notes: "Note"),
            ServiceLogRecord(date: at(2030, 2, 1, 10), odometerKm: 2000, totalCost: nil, serviceNames: ["Washing"]),
            ServiceLogRecord(date: at(2030, 3, 1, 9, 30), odometerKm: 2600.5, totalCost: 100, serviceNames: ["Tyre pressure"]),
        ]
        let table = try #require(CSVTable.parse(ServiceCSV.plain(records, currencyCode: "XXX", timeZone: utc)))
        let mapping = ImportMapping(header: table.header)
        var options = HistoryImport.detect(table, mapping: mapping).options
        options.fileKind = .service
        #expect(HistoryImport.missingChoices(mapping: mapping, options: options).isEmpty)
        let plan = HistoryImport.plan(table, mapping: mapping, options: options, existingFills: [], existingServices: [], calendar: calendar)
        #expect(plan.skipped.isEmpty)
        #expect(plan.services.count == 3)
        for (imported, original) in zip(plan.services, records) {
            #expect(imported.date == original.date)
            #expect(imported.odometerKm == original.odometerKm)
            #expect(imported.totalCost == original.totalCost)
            #expect(imported.serviceNames == original.serviceNames)
            #expect(imported.notes == original.notes)
        }
    }
}
