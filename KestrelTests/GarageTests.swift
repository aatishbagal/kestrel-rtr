import BikeKit
import Foundation
import FuelKit
import SwiftData
import Testing
import UIKit
@testable import Kestrel

private func date(_ text: String) throws -> Date {
    try #require(try? Date("\(text):00Z", strategy: .iso8601))
}

private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}

private func emptyDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "GarageTests.\(UUID().uuidString)"))
}

@Suite struct BikeIDTests {
    private func context() throws -> ModelContext {
        ModelContext(try ModelContainer.kestrelInMemory())
    }

    @Test func anExistingBikeGetsAnIDOnce() throws {
        let context = try context()
        let bike = Bike()
        bike.id = nil
        context.insert(bike)
        try context.save()
        #expect(Bike.activeID(in: context) == nil)

        try Bike.assignIDs(in: context)
        let id = try #require(bike.id)
        try Bike.assignIDs(in: context)
        #expect(bike.id == id)
        #expect(Bike.activeID(in: context) == id)
    }

    @Test func aSecondRecordOfTheBikeSharesItsID() throws {
        let context = try context()
        let first = Bike()
        let second = Bike()
        second.id = nil
        context.insert(first)
        context.insert(second)
        try Bike.assignIDs(in: context)
        #expect(second.id == first.id)
    }

    @Test func namingTheBikeCreatesARecordWithAnID() throws {
        let context = try context()
        try Bike.assignIDs(in: context)
        #expect(try context.fetchCount(FetchDescriptor<Bike>()) == 0)
        try Bike.rename(to: "Test bike", in: context)
        #expect(Bike.activeID(in: context) != nil)
    }

    // Old records keep nil, and are read together with the new ones.
    @Test func importedRecordsGetTheActiveIDAndOldOnesAreLeftAlone() throws {
        let context = try context()
        let old = FuelFill(date: try date("2026-01-01T10:00"), litres: 5, odometerKm: 100)
        context.insert(old)
        let bike = Bike()
        context.insert(bike)
        context.insert(FuelFill(date: try date("2026-02-01T10:00"), litres: 5, odometerKm: 300, bikeID: Bike.activeID(in: context)))
        try Bike.assignIDs(in: context)
        try context.save()
        let fills = try context.fetch(FetchDescriptor<FuelFill>(sortBy: [SortDescriptor(\.date)]))
        #expect(fills.map(\.bikeID) == [nil, bike.id])
    }
}

@Suite struct BikeDocumentTests {
    @Test func renewingArchivesTheOldDocumentAndKeepsBoth() throws {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        let bike = Bike()
        context.insert(bike)
        let old = BikeDocument(
            kind: .custom, customName: "Test permit", expiryDate: try date("2027-01-10T12:00"),
            referenceNumber: "TEST-1", provider: "Test office", cost: 100, notes: "Old note"
        )
        context.insert(old)
        try old.add([AttachmentContent(kind: .pdf, data: Data([1, 2, 3]))], in: context)

        let renewed = try old.renew(expiryDate: try date("2028-01-10T12:00"), cost: 120, notes: nil, in: context)

        #expect(try context.fetchCount(FetchDescriptor<BikeDocument>()) == 2)
        #expect(old.isArchived)
        #expect(old.cost == 100)
        #expect(old.referenceNumber == "TEST-1")
        #expect(old.notes == "Old note")
        #expect(old.attachments?.count == 1)
        #expect(!renewed.isArchived)
        #expect(renewed.renewedFromID == old.id)
        #expect(renewed.title == "Test permit")
        #expect(renewed.provider == "Test office")
        #expect(renewed.referenceNumber == nil)
        #expect(renewed.cost == 120)
        #expect(renewed.bikeID == bike.id)
        #expect(renewed.attachments?.isEmpty ?? true)
    }

    @Test func deletingADocumentDeletesItsScans() throws {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        let document = BikeDocument(kind: .puc, expiryDate: try date("2027-01-10T12:00"))
        context.insert(document)
        try document.add([AttachmentContent(kind: .image, data: Data([1]))], in: context)
        #expect(try context.fetchCount(FetchDescriptor<DocumentAttachment>()) == 1)
        context.delete(document)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<DocumentAttachment>()) == 0)
    }
}

@Suite struct AttachmentContentTests {
    private func png(width: CGFloat, height: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private var pdf: Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 100, height: 100)).pdfData { $0.beginPage() }
    }

    @Test func largeImagesAreScaledDownAndSavedAsJPEG() async throws {
        let content = try await AttachmentContent.image(png(width: 3_200, height: 800))
        let image = try #require(UIImage(data: content.data)?.cgImage)
        #expect(content.kind == .image)
        #expect(content.data.starts(with: [0xFF, 0xD8]))
        #expect(image.width == 1_600)
        #expect(image.height == 400)
    }

    @Test func smallImagesAreNotEnlarged() async throws {
        let content = try await AttachmentContent.image(png(width: 300, height: 200))
        #expect(UIImage(data: content.data)?.cgImage?.width == 300)
    }

    @Test func pdfsAreKeptAsImported() throws {
        let data = pdf
        #expect(try AttachmentContent.pdf(data) == AttachmentContent(kind: .pdf, data: data))
    }

    @Test func largePDFsAndUnreadableFilesAreRefused() async {
        #expect(throws: AttachmentContent.Failure.tooLarge) {
            try AttachmentContent.pdf(Data(count: AttachmentContent.maximumPDFBytes + 1))
        }
        #expect(throws: AttachmentContent.Failure.unreadable) {
            try AttachmentContent.pdf(Data([1, 2, 3]))
        }
        await #expect(throws: AttachmentContent.Failure.unreadable) {
            try await AttachmentContent.image(Data([1, 2, 3]))
        }
    }

    @Test func sharedFileNamesAreSafe() {
        #expect(SharedAttachment(kind: .pdf, data: Data(), title: "Test/permit").fileName == "Test-permit.pdf")
        #expect(SharedAttachment(kind: .image, data: Data(), title: "PUC").fileName == "PUC.jpg")
    }
}

private final class FakeAuthenticator: OwnerAuthenticating {
    var answer = OwnerAuthentication.confirmed
    private(set) var requests = 0

    func authenticate(reason: String) async -> OwnerAuthentication {
        requests += 1
        return answer
    }
}

@Suite struct DocumentScanLockTests {
    private let authenticator = FakeAuthenticator()
    private let defaults: UserDefaults
    private let lock: DocumentScanLock

    init() throws {
        defaults = try emptyDefaults()
        lock = DocumentScanLock(authenticator: authenticator, defaults: defaults)
    }

    @Test func scansAreLockedByDefaultAndLockAgain() async {
        #expect(lock.isSwitchedOn)
        #expect(!lock.showsScans)
        await lock.unlock()
        #expect(lock.showsScans)
        lock.lock()
        #expect(!lock.showsScans)
        #expect(authenticator.requests == 1)
    }

    @Test func aRefusalKeepsScansHidden() async {
        authenticator.answer = .refused
        await lock.unlock()
        #expect(!lock.showsScans)
        #expect(lock.message == nil)
    }

    @Test func withoutAPasscodeScansStayHiddenAndTheReasonIsShown() async {
        authenticator.answer = .unavailable
        await lock.unlock()
        #expect(!lock.showsScans)
        #expect(lock.message == DocumentScanLock.unavailableMessage)
    }

    @Test func switchedOffNothingIsAsked() async {
        defaults.set(false, forKey: SettingsKeys.locksDocumentScans)
        #expect(lock.showsScans)
        await lock.unlock()
        #expect(authenticator.requests == 0)
    }

    @Test func switchingOffNeedsTheOwnerAndSwitchingOnDoesNot() async {
        authenticator.answer = .refused
        await lock.setSwitchedOn(false)
        #expect(lock.isSwitchedOn)
        authenticator.answer = .confirmed
        await lock.setSwitchedOn(false)
        #expect(!lock.isSwitchedOn)
        await lock.setSwitchedOn(true)
        #expect(lock.isSwitchedOn)
        #expect(authenticator.requests == 2)
    }

    // Otherwise a phone without a passcode could never show them.
    @Test func withoutAPasscodeTheLockCanBeSwitchedOff() async {
        authenticator.answer = .unavailable
        await lock.setSwitchedOn(false)
        #expect(!lock.isSwitchedOn)
    }
}

@Suite struct DocumentExportTests {
    @Test func theZipListsDocumentsWithoutNumbersProvidersOrScans() throws {
        let container = try ModelContainer.kestrelInMemory()
        #expect(try AllRidesExport.documentsCSV(in: container, currencyCode: "EUR") == nil)

        let context = ModelContext(container)
        let document = BikeDocument(
            kind: .insurance, expiryDate: try date("2027-03-01T12:00"),
            referenceNumber: "SECRET-NUMBER", provider: "SECRET-PROVIDER", cost: 50, notes: "SECRET-NOTE"
        )
        context.insert(document)
        try document.add([AttachmentContent(kind: .pdf, data: Data("SECRET-SCAN".utf8))], in: context)

        let csv = try #require(try AllRidesExport.documentsCSV(in: container, currencyCode: "EUR"))
        #expect(csv.contains("insurance"))
        #expect(csv.contains("EUR"))
        #expect(!csv.contains("SECRET"))
    }
}

private final class ReminderHarness {
    let host = FakeNotificationHost()
    let defaults: UserDefaults
    let context: ModelContext
    let notifications: NotificationService
    let reminders: GarageReminderService
    private let bike = Odometer()

    private final class Odometer {
        var km: Double?
    }

    init(now: Date, authorization: NotificationAuthorization = .allowed) throws {
        defaults = try emptyDefaults()
        context = ModelContext(try ModelContainer.kestrelInMemory())
        host.status = authorization
        notifications = NotificationService(host: host, defaults: defaults, isAppActive: { false })
        let bike = bike
        reminders = GarageReminderService(
            notifications: notifications, modelContext: context, defaults: defaults, calendar: utc, now: { now }, odometerKm: { bike.km }
        )
    }

    func ride(to km: Double) {
        bike.km = km
        reminders.odometerChanged(to: km)
    }

    func insertOilService(at km: Double, on date: Date) throws {
        context.insert(ServiceRecord(date: date, odometerKm: km, serviceNames: ["Engine oil"]))
        try context.save()
    }

    // Reminders are handed over in a task of their own.
    func waitForSchedule(_ isDone: (FakeNotificationHost) -> Bool) async {
        for _ in 0..<200 where !isDone(host) {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

@Suite struct GarageReminderServiceTests {
    @Test func aDocumentIsScheduledAtNineAndFollowsItsChanges() async throws {
        let harness = try ReminderHarness(now: try date("2027-01-01T08:00"))
        await harness.notifications.refreshAuthorization()
        let document = BikeDocument(kind: .puc, expiryDate: try date("2027-01-06T12:00"), referenceNumber: "TEST-1")
        harness.context.insert(document)
        try harness.context.save()

        await harness.waitForSchedule { $0.scheduled.count == 2 }
        let tomorrow = try #require(harness.host.scheduled[DocumentReminders.identifier(for: document.id, leadDays: 1)])
        #expect(harness.host.scheduled.count == 2)
        #expect(tomorrow.notification.title == "PUC expires tomorrow")
        #expect(tomorrow.notification.body.isEmpty)
        #expect(tomorrow.notification.route == .document(document.id))
        #expect(tomorrow.date.day == 5)
        #expect(tomorrow.date.hour == 9)

        let renewed = try document.renew(expiryDate: try date("2027-07-06T12:00"), cost: nil, notes: nil, in: harness.context)
        harness.reminders.documentChanged(document.id)
        await harness.waitForSchedule { $0.scheduled.count == 4 }
        #expect(harness.host.scheduled.keys.allSatisfy { $0.contains(renewed.id.uuidString) })

        harness.context.delete(renewed)
        try harness.context.save()
        await harness.waitForSchedule { $0.scheduled.isEmpty }
        #expect(harness.host.scheduled.isEmpty)
    }

    @Test func nothingIsPlannedWithoutPermissionOrWithTheSwitchOff() async throws {
        let harness = try ReminderHarness(now: try date("2027-01-01T08:00"), authorization: .notDetermined)
        harness.context.insert(BikeDocument(kind: .puc, expiryDate: try date("2027-06-01T12:00")))
        try harness.context.save()
        await harness.notifications.refreshAuthorization()
        #expect(harness.reminders.plannedReminders().isEmpty)
        #expect(harness.host.requests == 0)

        harness.host.status = .allowed
        await harness.notifications.refreshAuthorization()
        #expect(harness.reminders.plannedReminders().count == 4)

        harness.defaults.set(false, forKey: SettingsKeys.notifiesDocuments)
        #expect(harness.reminders.plannedReminders().isEmpty)
    }

    @Test func aServiceIsAnnouncedOncePerStepAndClearedWhenRecorded() async throws {
        let now = try date("2027-01-10T08:00")
        let harness = try ReminderHarness(now: now)
        harness.context.insert(ServiceIntervalSetting(serviceName: "Engine oil", everyKm: 3_000))
        try harness.insertOilService(at: 1_000, on: now - 40 * 86_400)
        await harness.notifications.refreshAuthorization()

        harness.ride(to: 2_000)
        #expect(harness.host.posted.isEmpty)
        harness.ride(to: 3_990)
        harness.ride(to: 3_995)
        #expect(harness.host.posted.map(\.title) == ["Engine oil due soon"])
        #expect(harness.host.posted.first?.route == .service)
        harness.ride(to: 4_010)
        harness.ride(to: 4_020)
        #expect(harness.host.posted.map(\.title) == ["Engine oil due soon", "Engine oil overdue"])

        try harness.insertOilService(at: 4_020, on: now)
        harness.reminders.refresh()
        #expect(harness.host.removed.contains(ServiceReminders.kmIdentifier(for: "Engine oil")))
        #expect(harness.host.posted.count == 2)
    }
}

@Suite struct AdaptiveColumnsTests {
    @Test func twoColumnsOnlyWhereBothFit() {
        let layout = AdaptiveColumns(minimumWidth: 300, spacing: 10)
        #expect(layout.columnCount(width: 343) == 1)
        #expect(layout.columnCount(width: 408) == 1)
        #expect(layout.columnCount(width: 610) == 2)
        #expect(layout.columnCount(width: 2_000) == 2)
        #expect(layout.columnCount(width: 0) == 1)
    }
}
