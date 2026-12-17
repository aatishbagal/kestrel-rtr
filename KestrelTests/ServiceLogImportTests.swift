import BikeKit
import FuelKit
import Foundation
import SwiftData
import Testing
@testable import Kestrel

private let now = Date(timeIntervalSince1970: 1_900_000_000)

// Invented rows in the shape of a common fuel-log export: one file with fuel and service rows.
private let sampleFile = """
"Type","km/L","Date","Time","Vehicle","Odometer","Filled Up","Cost/Liter","Liters","Total Cost","Octane","Gas Brand","Location","Tags","Payment Type","Tire Pressure","Notes","Services"
"Gas","0.0","2030-01-01","7:00 PM","Test Bike","1,000","Reset","$100.00","10.00","$1,000.00","95","Brand A","Somewhere","","Cash","","Invented note 4471",""
"Gas","40.0","2030-01-11","8:00 AM","Test Bike","1,400","Full","$100.00","10.00","$1,000.00","95","Brand A","Somewhere","","Cash","","",""
"Service","0.0","2030-01-20","9:00 AM","Test Bike","1,850","","$0.00","0.00","$1,200.50","","","Somewhere","","Cash","","Invented service note 4471","Engine Oil, Brake Pads, Front"

"""

@MainActor
private func samplePlan(fills: [FuelFillRecord] = [], services: [ServiceLogRecord] = []) throws -> ImportPlan {
    let table = try FuelHistoryFile.table(from: Data(sampleFile.utf8))
    let mapping = ImportMapping(header: table.header)
    let options = HistoryImport.detect(table, mapping: mapping).options
    return HistoryImport.plan(table, mapping: mapping, options: options, existingFills: fills, existingServices: services)
}

@MainActor
@Suite struct ServiceLogStorageTests {
    @Test func storesEveryFieldOfAServiceEntry() throws {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        context.insert(ServiceRecord(
            date: now,
            odometerKm: 1500,
            totalCost: 750,
            serviceNames: ["Engine oil", "Brake pads, front", " Own  name "],
            notes: "Note",
            createdAt: now
        ))
        try context.save()

        let stored = try #require(try context.fetch(FetchDescriptor<ServiceRecord>()).first)
        #expect(stored.serviceNamesText == "Engine oil\nBrake pads, front\nOwn name")
        let record = stored.record
        #expect(record.serviceNames == ["Engine oil", "Brake pads, front", "Own name"])
        #expect(record.date == now)
        #expect(record.odometerKm == 1500)
        #expect(record.totalCost == 750)
        #expect(record.notes == "Note")
        #expect(stored.importBatchID == nil)
    }

    @Test func storesIntervalsWithNoDefaults() throws {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        context.insert(ServiceIntervalSetting(serviceName: "Engine oil", everyKm: 3000))
        try context.save()
        let setting = try #require(try context.fetch(FetchDescriptor<ServiceIntervalSetting>()).first)
        #expect(setting.interval == ServiceInterval(serviceName: "Engine oil", everyKm: 3000, everyMonths: nil))
        #expect(ServiceIntervalSetting().interval.isSet == false)
    }

    @Test func fillUpsTypedInKestrelHaveNoImportBatch() {
        #expect(FuelFill().importBatchID == nil)
    }
}

@MainActor
@Suite struct FuelImportSaveTests {
    @Test func savesOneBatchAndUndoRemovesOnlyThatBatch() async throws {
        let container = try ModelContainer.kestrelInMemory()
        let context = container.mainContext
        let typedFill = FuelFill(date: now, litres: 5, odometerKm: 9000)
        let typedService = ServiceRecord(date: now, odometerKm: 9000, serviceNames: ["Washing"])
        context.insert(typedFill)
        context.insert(typedService)
        try context.save()

        let saver = FuelHistorySaver(modelContainer: container)
        let first = try await saver.save(try samplePlan())
        #expect(first.fills == 2)
        #expect(first.services == 1)

        let second = try await saver.save(try samplePlan(fills: [typedFill.record], services: [typedService.record]))
        // Saving the same plan again would duplicate; a real import plans against the log first.
        #expect(second.batchID != first.batchID)

        let fills = try context.fetch(FetchDescriptor<FuelFill>())
        let services = try context.fetch(FetchDescriptor<ServiceRecord>())
        #expect(fills.count == 5)
        #expect(services.count == 3)
        #expect(fills.filter { $0.importBatchID == first.batchID }.count == 2)
        #expect(services.filter { $0.importBatchID == first.batchID }.first?.serviceNames == ["Engine oil", "Brake pads, front"])
        #expect(fills.first { $0.missedPreviousFill }?.importBatchID != nil)

        let removed = try await saver.undo(batchID: first.batchID)
        #expect(removed.fills == 2)
        #expect(removed.services == 1)
        let left = try context.fetch(FetchDescriptor<FuelFill>())
        #expect(left.count == 3)
        #expect(left.contains { $0.id == typedFill.id })
        #expect(left.allSatisfy { $0.importBatchID != first.batchID })
        #expect(try context.fetch(FetchDescriptor<ServiceRecord>()).count == 2)
    }

    @Test func plansAgainstTheLogSoASecondImportAddsNothing() async throws {
        let container = try ModelContainer.kestrelInMemory()
        let saver = FuelHistorySaver(modelContainer: container)
        _ = try await saver.save(try samplePlan())
        let fills = try container.mainContext.fetch(FetchDescriptor<FuelFill>()).map(\.record)
        let services = try container.mainContext.fetch(FetchDescriptor<ServiceRecord>()).map(\.record)
        let again = try samplePlan(fills: fills, services: services)
        #expect(again.isEmpty)
        #expect(again.duplicateFills == 2)
        #expect(again.duplicateServices == 1)
    }

    @Test func aCancelledImportSavesNothing() async throws {
        let container = try ModelContainer.kestrelInMemory()
        let saver = FuelHistorySaver(modelContainer: container)
        let plan = try samplePlan()
        // The task cannot start before this test yields the main actor, so it is cancelled before it runs.
        let task = Task { try await saver.save(plan) }
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        #expect(try container.mainContext.fetchCount(FetchDescriptor<FuelFill>()) == 0)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<ServiceRecord>()) == 0)
    }

    @Test func refusesLargeAndEmptyFiles() {
        #expect(throws: FuelHistoryFile.Failure.tooLarge) {
            try FuelHistoryFile.table(from: Data(count: HistoryImport.maximumFileBytes + 1))
        }
        #expect(throws: FuelHistoryFile.Failure.empty) {
            try FuelHistoryFile.table(from: Data("date,odometer\n".utf8))
        }
        #expect(throws: FuelHistoryFile.Failure.empty) {
            try FuelHistoryFile.table(from: Data())
        }
    }

    @Test func nothingFromAnImportReachesTheTrafficLogOrTheCaptureExport() async throws {
        let capture = PacketCapture(bikeService: MockBikeService(status: .disconnected))
        let container = try ModelContainer.kestrelInMemory()
        let saver = FuelHistorySaver(modelContainer: container)
        let result = try await saver.save(try samplePlan())
        _ = try await saver.undo(batchID: result.batchID)
        capture.flushPendingEntries()

        #expect(capture.allEntries.isEmpty)
        for redacts in [true, false] {
            let json = String(decoding: try CaptureExport(entries: capture.entries, redactsIdentifiers: redacts, source: .real, trialSessions: []).data(), as: UTF8.self)
            #expect(!json.contains("4471"))
            #expect(!json.contains("Test Bike"))
            #expect(!json.contains("Brand A"))
            #expect(!json.contains("Somewhere"))
        }
    }
}
