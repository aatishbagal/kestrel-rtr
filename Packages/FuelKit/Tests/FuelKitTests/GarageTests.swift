import Foundation
import Testing
@testable import FuelKit

private let utc = TimeZone(secondsFromGMT: 0) ?? .gmt

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar
}

private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) throws -> Date {
    try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
}

private func document(
    _ kind: DocumentKind = .puc,
    name: String? = nil,
    expiry: Date,
    issue: Date? = nil,
    cost: Double? = nil,
    reminders: Bool = true,
    archived: Bool = false,
    created: Date? = nil
) -> DocumentRecord {
    DocumentRecord(
        kind: kind,
        customName: name,
        expiryDate: expiry,
        issueDate: issue,
        cost: cost,
        remindersEnabled: reminders,
        isArchived: archived,
        createdAt: created ?? expiry.addingTimeInterval(-86_400 * 365)
    )
}

@Suite struct DocumentExpiryTests {
    @Test func expiringSoonIsTheLastThirtyDays() {
        #expect(DocumentExpiry.expiringSoonDays == 30)
        #expect(DocumentExpiry.status(daysLeft: 31) == .valid)
        #expect(DocumentExpiry.status(daysLeft: 30) == .expiringSoon)
        #expect(DocumentExpiry.status(daysLeft: 0) == .expiringSoon)
        #expect(DocumentExpiry.status(daysLeft: -1) == .expired)
    }

    @Test func countsCalendarDaysWhateverTheHour() throws {
        let expiry = try day(2030, 3, 1)
        #expect(DocumentExpiry.daysLeft(until: expiry, now: try day(2030, 2, 28, hour: 23, minute: 59), calendar: calendar) == 1)
        #expect(DocumentExpiry.daysLeft(until: expiry, now: try day(2030, 3, 1, hour: 23, minute: 59), calendar: calendar) == 0)
        #expect(DocumentExpiry.daysLeft(until: expiry, now: try day(2030, 3, 2, hour: 0), calendar: calendar) == -1)
        #expect(DocumentExpiry.status(of: expiry, now: try day(2030, 3, 1, hour: 23), calendar: calendar) == .expiringSoon)
    }

    @Test func countsLeapDays() throws {
        #expect(DocumentExpiry.daysLeft(until: try day(2032, 3, 1), now: try day(2032, 2, 28), calendar: calendar) == 2)
        #expect(DocumentExpiry.daysLeft(until: try day(2031, 3, 1), now: try day(2031, 2, 28), calendar: calendar) == 1)
    }

    @Test func storesMiddaySoANearbyTimeZoneKeepsTheDay() throws {
        let stored = DocumentExpiry.stored(try day(2030, 1, 10, hour: 0), calendar: calendar)
        #expect(stored == (try day(2030, 1, 10, hour: 12)))
        var west = calendar
        west.timeZone = try #require(TimeZone(secondsFromGMT: -8 * 3600))
        #expect(west.component(.day, from: stored) == 10)
    }

    @Test func saysHowLongIsLeft() {
        #expect(DocumentExpiry.text(daysLeft: 12) == "12 days left")
        #expect(DocumentExpiry.text(daysLeft: 1) == "1 day left")
        #expect(DocumentExpiry.text(daysLeft: 0) == "Expires today")
        #expect(DocumentExpiry.text(daysLeft: -1) == "Expired 1 day ago")
        #expect(DocumentExpiry.text(daysLeft: -40) == "Expired 40 days ago")
    }

    @Test func titlesComeFromTheKindOrTheName() {
        #expect(DocumentRecord.title(kind: .puc, customName: "Ignored") == "PUC")
        #expect(DocumentRecord.title(kind: .insurance, customName: nil) == "Insurance")
        #expect(DocumentRecord.title(kind: .custom, customName: "  Test   licence ") == "Test licence")
        #expect(DocumentRecord.title(kind: .custom, customName: " ") == "Document")
    }
}

@Suite struct DocumentReminderTests {
    @Test func remindsAtNineOnEachLeadDay() throws {
        let item = document(expiry: try day(2030, 6, 30))
        let reminders = DocumentReminders.reminders(for: item, now: try day(2030, 1, 1), calendar: calendar)
        #expect(DocumentReminders.leadDays == [30, 7, 1, 0])
        #expect(reminders.map(\.fireDate) == [
            try day(2030, 5, 31, hour: 9), try day(2030, 6, 23, hour: 9), try day(2030, 6, 29, hour: 9), try day(2030, 6, 30, hour: 9),
        ])
        #expect(reminders.map(\.text) == ["PUC expires in 30 days", "PUC expires in 7 days", "PUC expires tomorrow", "PUC expires today"])
        #expect(reminders.map(\.identifier) == DocumentReminders.identifiers(for: item.id))
        #expect(Set(reminders.map(\.identifier)).count == 4)
        #expect(reminders.allSatisfy { $0.subject == .document(item.id) })
    }

    @Test func leavesOutDaysAlreadyPast() throws {
        let item = document(expiry: try day(2030, 6, 30))
        let afterSeven = DocumentReminders.reminders(for: item, now: try day(2030, 6, 23, hour: 9), calendar: calendar)
        #expect(afterSeven.map(\.text) == ["PUC expires tomorrow", "PUC expires today"])
        #expect(DocumentReminders.reminders(for: item, now: try day(2030, 6, 30, hour: 8), calendar: calendar).count == 1)
        #expect(DocumentReminders.reminders(for: item, now: try day(2030, 6, 30, hour: 10), calendar: calendar).isEmpty)
        #expect(DocumentReminders.reminders(for: item, now: try day(2031, 1, 1), calendar: calendar).isEmpty)
    }

    @Test func countsBackOverALeapDay() throws {
        let leap = DocumentReminders.reminders(for: document(expiry: try day(2032, 3, 1)), now: try day(2032, 1, 1), calendar: calendar)
        #expect(leap.map(\.fireDate) == [
            try day(2032, 1, 31, hour: 9), try day(2032, 2, 23, hour: 9), try day(2032, 2, 29, hour: 9), try day(2032, 3, 1, hour: 9),
        ])
        let onLeapDay = DocumentReminders.reminders(for: document(expiry: try day(2032, 2, 29)), now: try day(2032, 2, 28), calendar: calendar)
        #expect(onLeapDay.map(\.fireDate) == [try day(2032, 2, 29, hour: 9)])
    }

    @Test func staysAtNineAcrossAClockChange() throws {
        var local = calendar
        local.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let expiry = try #require(local.date(from: DateComponents(year: 2030, month: 4, day: 2, hour: 12)))
        let reminders = DocumentReminders.reminders(for: document(expiry: expiry), now: try day(2030, 1, 1), calendar: local)
        #expect(reminders.count == 4)
        #expect(reminders.allSatisfy { local.component(.hour, from: $0.fireDate) == 9 })
    }

    @Test func archivedAndSwitchedOffDocumentsStayQuiet() throws {
        let now = try day(2030, 1, 1)
        let expiry = try day(2030, 6, 30)
        #expect(DocumentReminders.reminders(for: document(expiry: expiry, archived: true), now: now, calendar: calendar).isEmpty)
        #expect(DocumentReminders.reminders(for: document(expiry: expiry, reminders: false), now: now, calendar: calendar).isEmpty)
    }

    @Test func theBudgetKeepsTheNearestAndStaysBelowTheSystemLimit() throws {
        #expect(GarageReminders.pendingBudget < 64)
        let now = try day(2030, 1, 1)
        let all = try (1...30).flatMap { index in
            let expiry = try #require(calendar.date(byAdding: .day, value: 400 - index * 10, to: now))
            return DocumentReminders.reminders(for: document(expiry: expiry), now: now, calendar: calendar)
        }
        #expect(all.count > GarageReminders.pendingBudget)
        let plan = GarageReminders.plan(all.shuffled(), now: now)
        #expect(plan.count == GarageReminders.pendingBudget)
        #expect(plan.map(\.fireDate) == plan.map(\.fireDate).sorted())
        let last = try #require(plan.last)
        let left = all.filter { !plan.contains($0) }
        #expect(left.allSatisfy { $0.fireDate >= last.fireDate })
        // Later, once the first ones are past, the same documents fill the budget again.
        let refilled = GarageReminders.plan(all, now: last.fireDate)
        #expect(refilled.allSatisfy { $0.fireDate > last.fireDate })
        #expect(!refilled.isEmpty)
        #expect(GarageReminders.plan(all, now: now, budget: 0).isEmpty)
    }
}

@Suite struct ServiceReminderTests {
    private func service(_ date: Date, km: Double, _ names: String...) -> ServiceLogRecord {
        ServiceLogRecord(date: date, odometerKm: km, serviceNames: names)
    }

    @Test func monthsAreRemindedAheadOfTheDueDate() throws {
        #expect(ServiceReminders.leadDays == 7)
        let intervals = [
            ServiceInterval(serviceName: "Engine oil", everyKm: 3000, everyMonths: 6),
            ServiceInterval(serviceName: "engine oil", everyMonths: 1),
            ServiceInterval(serviceName: "Washing", everyKm: 500),
            ServiceInterval(serviceName: "Battery", everyMonths: 12),
        ]
        let records = [service(try day(2030, 1, 15), km: 1000, "Engine oil", "Washing")]
        let reminders = ServiceReminders.dated(intervals: intervals, records: records, now: try day(2030, 2, 1), calendar: calendar)
        let reminder = try #require(reminders.first)
        #expect(reminders.count == 1)
        #expect(reminder.fireDate == (try day(2030, 7, 8, hour: 9)))
        #expect(reminder.text == "Engine oil due in 7 days")
        #expect(reminder.subject == .service)
        #expect(ServiceReminders.dated(intervals: intervals, records: records, now: try day(2030, 7, 9), calendar: calendar).isEmpty)
    }

    @Test func namesTheMostPressingServiceFirst() throws {
        let now = try day(2030, 2, 1)
        let records = [service(try day(2030, 1, 1), km: 1000, "Engine oil", "Washing", "Battery")]
        func next(_ intervals: [ServiceInterval], km: Double) -> String? {
            let schedule = ServiceSchedule.schedule(intervals: intervals, records: records, currentOdometerKm: km, now: now, calendar: calendar)
            return ServiceSchedule.next(in: schedule, now: now)?.serviceName
        }
        let intervals = [
            ServiceInterval(serviceName: "Battery", everyMonths: 24),
            ServiceInterval(serviceName: "Engine oil", everyKm: 3000),
            ServiceInterval(serviceName: "Washing", everyKm: 5000),
        ]
        #expect(next(intervals, km: 2500) == "Engine oil")
        #expect(next(intervals + [ServiceInterval(serviceName: "Air filter", everyKm: 10)], km: 1000) == "Battery")
        #expect(next([ServiceInterval(serviceName: "Air filter", everyKm: 10)], km: 1000) == nil)
    }

    @Test func distanceIsAnnouncedOncePerTransition() throws {
        let now = try day(2030, 2, 1)
        let intervals = [ServiceInterval(serviceName: "Engine oil", everyKm: 3000)]
        let records = [service(try day(2030, 1, 1), km: 1000, "Engine oil")]
        var ledger = ServiceReminderLedger()
        func evaluate(_ km: Double?) -> ServiceReminderLedger.Changes {
            ledger.evaluate(intervals: intervals, records: records, currentOdometerKm: km, now: now)
        }
        #expect(evaluate(nil) == .init())
        #expect(evaluate(3000) == .init())
        #expect(evaluate(3700).post.map(\.text) == ["Engine oil due soon"])
        #expect(evaluate(3800) == .init())
        // A lower reading does not arm the same reminder again.
        #expect(evaluate(3000) == .init())
        #expect(evaluate(3900) == .init())
        #expect(evaluate(4001).post.map(\.text) == ["Engine oil overdue"])
        #expect(evaluate(5000) == .init())
    }

    @Test func aJumpPastBothIsAnnouncedAsOverdueOnly() throws {
        var ledger = ServiceReminderLedger()
        let changes = ledger.evaluate(
            intervals: [ServiceInterval(serviceName: "Washing", everyKm: 500)],
            records: [service(try day(2030, 1, 1), km: 1000, "Washing")],
            currentOdometerKm: 2000,
            now: try day(2030, 2, 1)
        )
        #expect(changes.post.map(\.text) == ["Washing overdue"])
    }

    @Test func recordingTheServiceClearsItAndStartsOver() throws {
        let now = try day(2030, 3, 1)
        let intervals = [ServiceInterval(serviceName: "Engine oil", everyKm: 3000)]
        var records = [service(try day(2030, 1, 1), km: 1000, "Engine oil")]
        var ledger = ServiceReminderLedger()
        let first = ledger.evaluate(intervals: intervals, records: records, currentOdometerKm: 4100, now: now)
        records.append(service(try day(2030, 2, 20), km: 4100, "Engine oil"))
        let cleared = ledger.evaluate(intervals: intervals, records: records, currentOdometerKm: 4100, now: now)
        #expect(cleared.post.isEmpty)
        #expect(cleared.remove == first.post.map(\.identifier))
        #expect(ledger.evaluate(intervals: intervals, records: records, currentOdometerKm: 4100, now: now) == .init())
        #expect(ledger.evaluate(intervals: intervals, records: records, currentOdometerKm: 6900, now: now).post.map(\.text) == ["Engine oil due soon"])
    }

    @Test func removingTheIntervalClearsItsReminder() throws {
        let records = [service(try day(2030, 1, 1), km: 1000, "Washing")]
        var ledger = ServiceReminderLedger()
        let now = try day(2030, 2, 1)
        _ = ledger.evaluate(intervals: [ServiceInterval(serviceName: "Washing", everyKm: 500)], records: records, currentOdometerKm: 1600, now: now)
        let changes = ledger.evaluate(intervals: [], records: records, currentOdometerKm: 1600, now: now)
        #expect(changes.remove == [ServiceReminders.kmIdentifier(for: "Washing")])
    }

    @Test func theLedgerSurvivesStorage() throws {
        let records = [service(try day(2030, 1, 1), km: 1000, "Washing")]
        let intervals = [ServiceInterval(serviceName: "Washing", everyKm: 500)]
        let now = try day(2030, 2, 1)
        var ledger = ServiceReminderLedger()
        _ = ledger.evaluate(intervals: intervals, records: records, currentOdometerKm: 1600, now: now)
        var restored = try JSONDecoder().decode(ServiceReminderLedger.self, from: JSONEncoder().encode(ledger))
        #expect(restored == ledger)
        #expect(restored.evaluate(intervals: intervals, records: records, currentOdometerKm: 1600, now: now) == .init())
    }
}

@Suite struct DocumentCostTests {
    @Test func documentsAreAThirdCategory() throws {
        let now = try day(2031, 3, 1)
        let fills = [
            FuelFillRecord(date: try day(2031, 1, 1), litres: 10, totalCost: 500, odometerKm: 1000),
            FuelFillRecord(date: try day(2031, 2, 1), litres: 10, totalCost: 500, odometerKm: 2000),
        ]
        let services = [ServiceLogRecord(date: try day(2031, 2, 2), odometerKm: 2000, totalCost: 500, serviceNames: ["Washing"])]
        let documents = [
            document(.insurance, expiry: try day(2032, 1, 1), issue: try day(2030, 12, 31), cost: 300, created: try day(2031, 1, 2)),
            document(expiry: try day(2031, 9, 1), cost: 200, created: try day(2031, 2, 10)),
            document(.custom, name: "Test licence", expiry: try day(2040, 1, 1)),
        ]
        let summary = CostsSummary(fills: fills, services: services, documents: documents, now: now, calendar: calendar)
        #expect(summary.fuelTotal == 1000)
        #expect(summary.serviceTotal == 500)
        #expect(summary.documentsTotal == 500)
        #expect(summary.total == 2000)
        #expect(summary.fuelShare == 0.5)
        #expect(summary.serviceShare == 0.25)
        #expect(summary.documentsShare == 0.25)
        #expect(summary.thisYear == 1700)
        #expect(summary.lastTwelveMonths == 2000)
        #expect(summary.costPerKm == 2)
    }

    @Test func aPeriodThatStartsLaterCountsWhenItWasPaid() throws {
        let entered = try day(2030, 5, 1)
        #expect(document(expiry: try day(2031, 6, 1), issue: try day(2030, 6, 1), created: entered).costDate == entered)
        #expect(document(expiry: try day(2031, 6, 1), issue: try day(2030, 4, 1), created: entered).costDate == (try day(2030, 4, 1)))
    }

    @Test func documentsAloneHaveNoCostPerKilometre() throws {
        let summary = CostsSummary(fills: [], services: [], documents: [document(expiry: try day(2031, 1, 1), cost: 90)], now: try day(2030, 6, 1), calendar: calendar)
        #expect(summary.hasData)
        #expect(summary.total == 90)
        #expect(summary.documentsShare == 1)
        #expect(summary.costPerKm == nil)
    }
}

@Suite struct DocumentCSVTests {
    @Test func writesOnlyTheAgreedColumns() throws {
        var licence = document(.custom, name: "Licence, test", expiry: try day(2031, 2, 3))
        licence.hasNotes = true
        let insurance = document(.insurance, name: "Left over", expiry: try day(2030, 12, 31), issue: try day(2030, 1, 1), cost: 1234.5)
        let csv = DocumentCSV.plain([licence, insurance], currencyCode: "XXX", timeZone: utc)
        #expect(csv.components(separatedBy: "\r\n") == [
            "kind,custom_name,issue_date,expiry_date,cost,currency,has_notes",
            "insurance,,2030-01-01,2030-12-31,1234.5,XXX,false",
            "custom,\"Licence, test\",,2031-02-03,,,true",
            "",
        ])
    }

    @Test func theReadmeSaysScansAreNeverExported() {
        let readme = RideLogArchive.readme(appVersion: "1.0.0 (1)")
        #expect(readme.contains("documents.csv"))
        #expect(readme.contains("Scans are never exported."))
    }

    @Test func theArchiveHoldsTheDocumentsListEvenWithoutRides() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "GarageTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        let zip = try await RideLogArchive.build(rideCount: 0, folderName: "Export", in: directory, appVersion: "1", documentsCSV: "kind\r\n", loadRide: { _ in nil })
        let data = try Data(contentsOf: zip)
        #expect(data.range(of: Data("Export/documents.csv".utf8)) != nil)
        await #expect(throws: RideLogArchive.ArchiveError.noRides) {
            try await RideLogArchive.build(rideCount: 0, folderName: "Export", in: directory, appVersion: "1", loadRide: { _ in nil })
        }
    }
}
