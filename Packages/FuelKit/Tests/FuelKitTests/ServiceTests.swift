import Foundation
import Testing
@testable import FuelKit

private let utc = TimeZone(secondsFromGMT: 0) ?? .gmt

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar
}

// Noon UTC on a made-up date, `day` days after 1 January 2030.
private func date(_ day: Int) -> Date {
    Date(timeIntervalSince1970: 1_893_499_200 + Double(day) * 86_400)
}

private func service(_ day: Int, km: Double, names: [String], cost: Double? = nil) -> ServiceLogRecord {
    ServiceLogRecord(date: date(day), odometerKm: km, totalCost: cost, serviceNames: names)
}

private func fill(_ day: Int, km: Double, cost: Double? = 1000) -> FuelFillRecord {
    FuelFillRecord(date: date(day), litres: 10, totalCost: cost, odometerKm: km)
}

@Suite struct ServiceNameTests {
    @Test func matchesPresetsAndSynonymsWhateverTheCase() {
        #expect(ServiceNames.canonical("ENGINE OIL") == "Engine oil")
        #expect(ServiceNames.canonical("  oil   change ") == "Engine oil")
        #expect(ServiceNames.canonical("Tire, Front") == "Tyre, front")
        #expect(ServiceNames.canonical("rear tire") == "Tyre, rear")
        #expect(ServiceNames.canonical("Tire Pressure") == "Tyre pressure")
        #expect(ServiceNames.canonical("Fork seals") == "Fork seals")
    }

    @Test func leavesCoolantOutOfThePresets() {
        #expect(!ServiceNames.presets.contains { $0.lowercased().contains("coolant") })
        #expect(ServiceNames.presets.count == 16)
    }

    @Test func joinsQualifiersAndKnownNamesThatHoldACommaBackTogether() {
        let names = ServiceNames.parseList("Engine Oil, Brake Pads, Front, Tire, Rear, Mirror, Left, Fork seals")
        #expect(names == ["Engine oil", "Brake pads, front", "Tyre, rear", "Mirror, Left", "Fork seals"])
    }

    @Test func joinsAKnownCompoundEvenWithoutAQualifier() {
        // "Clutch cable, throttle cable" is a known name, so the two pieces are one.
        #expect(ServiceNames.parseList("Clutch cable, Throttle cable, Battery") == ["Clutch and throttle cables", "Battery"])
        #expect(ServiceNames.parseList("Brake pad,front,Battery") == ["Brake pads, front", "Battery"])
    }

    @Test func splitsKestrelsOwnExportOnSemicolonsOnly() {
        #expect(ServiceNames.parseList("Brake pads, front; Custom, with comma; Washing") == ["Brake pads, front", "Custom, with comma", "Washing"])
    }

    @Test func keepsEachNameOnceAndDropsEmptyPieces() {
        #expect(ServiceNames.parseList("Washing, , wash, Washing") == ["Washing"])
        #expect(ServiceNames.parseList("  ").isEmpty)
    }
}

@Suite struct ServiceScheduleTests {
    private let now = date(400)

    @Test func usesTheKilometreIntervalAlone() {
        let records = [service(0, km: 1000, names: ["Engine oil"]), service(100, km: 4000, names: ["Engine oil", "Washing"])]
        let due = ServiceSchedule.due(for: "engine oil", records: records, interval: ServiceInterval(serviceName: "Engine oil", everyKm: 3000), currentOdometerKm: 5000, now: now, calendar: calendar)
        #expect(due.lastDoneKm == 4000)
        #expect(due.lastDoneDate == date(100))
        #expect(due.nextDueKm == 7000)
        #expect(due.remainingKm == 2000)
        #expect(due.nextDueDate == nil)
        #expect(due.status == .ok)
    }

    @Test func dueSoonStartsAtTenPercentOrOneHundredFiftyKilometres() {
        #expect(ServiceSchedule.dueSoonFraction == 0.1)
        #expect(ServiceSchedule.dueSoonMinimumKm == 150)
        #expect(ServiceSchedule.dueSoonWindowKm(every: 3000) == 300)
        #expect(ServiceSchedule.dueSoonWindowKm(every: 1000) == 150)

        let records = [service(0, km: 1000, names: ["Chain lubrication"])]
        let interval = ServiceInterval(serviceName: "Chain lubrication", everyKm: 1000)
        func status(at km: Double) -> ServiceDueStatus? {
            ServiceSchedule.due(for: "Chain lubrication", records: records, interval: interval, currentOdometerKm: km, now: date(1), calendar: calendar).status
        }
        #expect(status(at: 1849) == .ok)
        #expect(status(at: 1850) == .dueSoon)
        #expect(status(at: 2000) == .dueSoon)
        #expect(status(at: 2001) == .overdue)
    }

    @Test func usesTheMonthIntervalAlone() {
        let records = [service(0, km: 1000, names: ["Battery"])]
        let interval = ServiceInterval(serviceName: "Battery", everyMonths: 12)
        let due = ServiceSchedule.due(for: "Battery", records: records, interval: interval, currentOdometerKm: nil, now: date(300), calendar: calendar)
        #expect(due.nextDueDate == calendar.date(byAdding: .month, value: 12, to: date(0)))
        #expect(due.nextDueKm == nil)
        #expect(due.status == .ok)
        // 365 days long, so the last 36.5 days are due soon.
        #expect(ServiceSchedule.due(for: "Battery", records: records, interval: interval, currentOdometerKm: nil, now: date(330), calendar: calendar).status == .dueSoon)
        #expect(ServiceSchedule.due(for: "Battery", records: records, interval: interval, currentOdometerKm: nil, now: date(366), calendar: calendar).status == .overdue)
    }

    @Test func takesTheMorePressingOfBothIntervals() {
        let records = [service(0, km: 1000, names: ["Air filter"])]
        let interval = ServiceInterval(serviceName: "Air filter", everyKm: 10000, everyMonths: 6)
        let due = ServiceSchedule.due(for: "Air filter", records: records, interval: interval, currentOdometerKm: 2000, now: date(200), calendar: calendar)
        #expect(due.status == .overdue)
        #expect(due.nextDueKm == 11000)
    }

    @Test func hasNoStatusWithoutAnInterval() {
        let records = [service(0, km: 1000, names: ["Washing"])]
        let due = ServiceSchedule.due(for: "Washing", records: records, interval: nil, currentOdometerKm: 5000, now: now, calendar: calendar)
        #expect(due.lastDoneKm == 1000)
        #expect(due.status == nil)
        let empty = ServiceSchedule.due(for: "Washing", records: records, interval: ServiceInterval(serviceName: "Washing"), currentOdometerKm: 5000, now: now, calendar: calendar)
        #expect(empty.status == nil)
        #expect(empty.interval == nil)
    }

    @Test func hasNoStatusWhenNeverDone() {
        let due = ServiceSchedule.due(for: "Spark plug", records: [service(0, km: 1000, names: ["Washing"])], interval: ServiceInterval(serviceName: "Spark plug", everyKm: 8000), currentOdometerKm: 5000, now: now, calendar: calendar)
        #expect(due.lastDoneDate == nil)
        #expect(due.nextDueKm == nil)
        #expect(due.status == nil)
    }

    @Test func fallsBackToTheHighestOdometerInAnyRecord() {
        let fills = [fill(0, km: 1000), fill(10, km: 1400)]
        let services = [service(5, km: 1600, names: ["Washing"])]
        #expect(ServiceSchedule.currentOdometerKm(bike: 2000, fills: fills, services: services) == 2000)
        #expect(ServiceSchedule.currentOdometerKm(bike: nil, fills: fills, services: services) == 1600)
        #expect(ServiceSchedule.currentOdometerKm(bike: 0, fills: fills, services: []) == 1400)
        #expect(ServiceSchedule.currentOdometerKm(bike: nil, fills: [], services: []) == nil)
    }

    @Test func listsTheMostPressingFirst() {
        let records = [service(0, km: 1000, names: ["Engine oil", "Air filter", "Battery"])]
        let schedule = ServiceSchedule.schedule(
            intervals: [
                ServiceInterval(serviceName: "Battery", everyKm: 50000),
                ServiceInterval(serviceName: "Engine oil", everyKm: 1000),
                ServiceInterval(serviceName: "Air filter", everyKm: 1200),
                ServiceInterval(serviceName: "Washing"),
            ],
            records: records,
            currentOdometerKm: 2100,
            now: date(1),
            calendar: calendar
        )
        #expect(schedule.map(\.serviceName) == ["Engine oil", "Air filter", "Battery"])
        #expect(schedule.map(\.status) == [.overdue, .dueSoon, .ok])
    }
}

@Suite struct CostsSummaryTests {
    @Test func addsFuelAndServiceAndSplitsThem() {
        let summary = CostsSummary(
            fills: [fill(0, km: 1000, cost: 600), fill(10, km: 1500, cost: 600), fill(20, km: 2000, cost: nil)],
            services: [service(15, km: 1800, names: ["Engine oil"], cost: 300), service(16, km: 1800, names: ["Washing"])],
            now: date(30),
            calendar: calendar
        )
        #expect(summary.hasData)
        #expect(summary.fuelTotal == 1200)
        #expect(summary.serviceTotal == 300)
        #expect(summary.total == 1500)
        #expect(summary.fuelShare == 0.8)
        #expect(summary.serviceShare == 0.2)
        #expect(summary.costPerKm == 1.5)
    }

    @Test func countsThisYearAndTheLastTwelveMonths() {
        // Day 0 is 1 January 2030. Now is 1 March 2031.
        let now = date(424)
        let summary = CostsSummary(
            fills: [fill(0, km: 1000, cost: 100), fill(100, km: 2000, cost: 200), fill(400, km: 3000, cost: 400)],
            services: [service(410, km: 3100, names: ["Battery"], cost: 50), service(430, km: 3200, names: ["Battery"], cost: 1)],
            now: now,
            calendar: calendar
        )
        #expect(summary.thisYear == 450)
        #expect(summary.lastTwelveMonths == 650)
        #expect(summary.total == 751)
    }

    @Test func guardsAgainstAZeroSpan() {
        let summary = CostsSummary(fills: [fill(0, km: 1000, cost: 500)], services: [service(1, km: 1000, names: ["Washing"], cost: 50)], now: date(2), calendar: calendar)
        #expect(summary.costPerKm == nil)
        #expect(summary.total == 550)
    }

    @Test func hasNoDataWithoutACost() {
        let summary = CostsSummary(fills: [fill(0, km: 1000, cost: nil)], services: [], now: date(2), calendar: calendar)
        #expect(!summary.hasData)
        #expect(summary.fuelShare == nil)
        #expect(summary.costPerKm == nil)
    }
}

@Suite struct ServiceCSVTests {
    @Test func writesEveryFieldWithNamesInOneQuotedCell() throws {
        let id = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let record = ServiceLogRecord(
            id: id,
            date: date(0),
            odometerKm: 1234.5,
            totalCost: 1200.5,
            serviceNames: ["Engine oil", "Brake pads, front"],
            notes: "Said \"fine\""
        )
        let csv = ServiceCSV.plain([record, service(-1, km: 900, names: ["Washing"])], currencyCode: "XXX", timeZone: utc)
        let lines = csv.components(separatedBy: "\r\n")
        #expect(lines[0] == "id,date,odometer_km,services,total_cost,currency,notes,created_at")
        #expect(lines[1].hasSuffix(",2029-12-31T12:00:00Z,900,Washing,,,,2029-12-31T12:00:00Z"))
        #expect(lines[2] == "00000000-0000-0000-0000-000000000001,2030-01-01T12:00:00Z,1234.5,\"Engine oil; Brake pads, front\",1200.5,XXX,\"Said \"\"fine\"\"\",2030-01-01T12:00:00Z")
        #expect(lines.count == 4)
        #expect(lines[3].isEmpty)
    }
}
