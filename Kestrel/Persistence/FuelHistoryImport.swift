import FuelKit
import Foundation
import OSLog
import SwiftData

// Reading a file the rider picked. It is parsed on this phone only, never uploaded, kept or logged.
nonisolated enum FuelHistoryFile {
    enum Failure: Error, Equatable {
        case tooLarge
        case unreadable
        case empty

        var message: String {
            switch self {
            case .tooLarge:
                "This file is too large to import. Kestrel reads files of up to \(HistoryImport.maximumFileBytes / 1_000_000) MB."
            case .unreadable:
                "Kestrel could not read this file."
            case .empty:
                "This file has no rows to import."
            }
        }
    }

    @concurrent
    static func read(_ url: URL) async throws(Failure) -> CSVTable {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > HistoryImport.maximumFileBytes {
            throw .tooLarge
        }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { throw .unreadable }
        return try table(from: data)
    }

    static func table(from data: Data) throws(Failure) -> CSVTable {
        guard data.count <= HistoryImport.maximumFileBytes else { throw .tooLarge }
        guard let text = CSVTable.decode(data) else { throw .unreadable }
        guard let table = CSVTable.parse(text), !table.rows.isEmpty else { throw .empty }
        return table
    }

    @concurrent
    static func plan(
        _ table: CSVTable,
        mapping: ImportMapping,
        options: ImportOptions,
        existingFills: [FuelFillRecord],
        existingServices: [ServiceLogRecord]
    ) async -> ImportPlan {
        HistoryImport.plan(table, mapping: mapping, options: options, existingFills: existingFills, existingServices: existingServices)
    }
}

struct FuelImportResult: Hashable, Sendable {
    var batchID: UUID
    var fills: Int
    var services: Int
}

// Saves one import's records off the main thread, or removes them again. Every record of one import carries the
// same batch id. A failed or cancelled import saves nothing: records are inserted in chunks and saved once.
@ModelActor
actor FuelHistorySaver {
    static let chunkSize = 200

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "FuelImport")

    func save(_ plan: ImportPlan, batchID: UUID = UUID()) async throws -> FuelImportResult {
        do {
            let bikeID = Bike.activeID(in: modelContext)
            for (index, fill) in plan.fills.enumerated() {
                modelContext.insert(FuelFill(
                    date: fill.date,
                    litres: fill.litres,
                    totalCost: fill.totalCost,
                    odometerKm: fill.odometerKm,
                    isFullTank: fill.isFullTank,
                    missedPreviousFill: fill.missedPreviousFill,
                    brand: fill.brand,
                    notes: fill.notes,
                    createdAt: fill.createdAt,
                    importBatchID: batchID,
                    bikeID: bikeID
                ))
                try await pauseAfterChunk(index)
            }
            for (index, service) in plan.services.enumerated() {
                modelContext.insert(ServiceRecord(
                    date: service.date,
                    odometerKm: service.odometerKm,
                    totalCost: service.totalCost,
                    serviceNames: service.serviceNames,
                    notes: service.notes,
                    createdAt: service.createdAt,
                    importBatchID: batchID,
                    bikeID: bikeID
                ))
                try await pauseAfterChunk(index)
            }
            try Task.checkCancellation()
            try modelContext.save()
        } catch {
            modelContext.rollback()
            Self.logger.info("Import not saved")
            throw error
        }
        // Counts only: nothing from the file is logged.
        Self.logger.info("Imported \(plan.fills.count, privacy: .public) fill-ups and \(plan.services.count, privacy: .public) service entries")
        return FuelImportResult(batchID: batchID, fills: plan.fills.count, services: plan.services.count)
    }

    // Removes only the records of this one import. Records typed in Kestrel and other imports are untouched.
    func undo(batchID: UUID) throws -> FuelImportResult {
        let id: UUID? = batchID
        let fills = try modelContext.fetch(FetchDescriptor<FuelFill>(predicate: #Predicate { $0.importBatchID == id }))
        let services = try modelContext.fetch(FetchDescriptor<ServiceRecord>(predicate: #Predicate { $0.importBatchID == id }))
        for fill in fills {
            modelContext.delete(fill)
        }
        for service in services {
            modelContext.delete(service)
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
        Self.logger.info("Undid an import of \(fills.count, privacy: .public) fill-ups and \(services.count, privacy: .public) service entries")
        return FuelImportResult(batchID: batchID, fills: fills.count, services: services.count)
    }

    private func pauseAfterChunk(_ index: Int) async throws {
        guard index % Self.chunkSize == Self.chunkSize - 1 else { return }
        try Task.checkCancellation()
        await Task.yield()
    }
}
