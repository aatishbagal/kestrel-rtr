import CoreTransferable
import FuelKit
import Foundation
import OSLog
import SwiftData
import UniformTypeIdentifiers

// A ride's stored values without its samples, copied on the main actor so the export can be built elsewhere.
// Only ride data: nothing about the bike's identity, the rider or the account, and not the navigation
// destination, which can be an address.
nonisolated struct RideLogSource: Sendable {
    let rideID: UUID
    let summary: RideLogRide
    let compressedSamples: Data?

    @MainActor
    init(ride: Ride) {
        rideID = ride.id
        summary = RideLogRide(ride: ride)
        compressedSamples = ride.samples
    }

    init(rideID: UUID, summary: RideLogRide, compressedSamples: Data?) {
        self.rideID = rideID
        self.summary = summary
        self.compressedSamples = compressedSamples
    }

    // The summary with its samples decoded. A ride whose samples cannot be read is exported without them.
    func decoded() -> RideLogRide {
        var ride = summary
        if let compressedSamples {
            do {
                ride.samples = try RideSampleCodec.decompress(compressedSamples).map(RideLogSample.init)
            } catch {
                RideLogExportInfo.logger.error("Could not decode ride samples for export")
            }
        }
        return ride
    }
}

nonisolated extension RideLogSample {
    init(_ sample: RideSample) {
        self.init(
            timestamp: sample.timestamp,
            latitude: sample.latitude,
            longitude: sample.longitude,
            altitude: sample.altitude,
            gpsSpeed: sample.gpsSpeed,
            bikeSpeed: sample.bikeSpeed,
            course: sample.course,
            horizontalAccuracy: sample.horizontalAccuracy,
            rpm: sample.rpm,
            gear: sample.gear,
            leanAngle: sample.leanAngle,
            longitudinalG: sample.longitudinalG,
            lateralG: sample.lateralG,
            heartRate: sample.heartRate
        )
    }
}

nonisolated enum RideLogExportInfo {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "RideLogExport")

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

// One ride's log as a CSV or JSON file, built off the main actor only when the share sheet asks for it.
nonisolated struct RideLogExport: Transferable {
    enum Format: Sendable {
        case csv
        case json

        var fileExtension: String {
            switch self {
            case .csv: "csv"
            case .json: "json"
            }
        }
    }

    let format: Format
    let source: RideLogSource

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            SentTransferredFile(try await export.write())
        }
        .exportingCondition { $0.format == .csv }
        FileRepresentation(exportedContentType: .json) { export in
            SentTransferredFile(try await export.write())
        }
        .exportingCondition { $0.format == .json }
    }

    var fileName: String {
        let base = RideLogFileName.base(name: source.summary.name, startDate: source.summary.startDate)
        return "\(base).\(format.fileExtension)"
    }

    // Replaces this ride's earlier export of the same format. The contents are never logged.
    @concurrent
    func write() async throws -> URL {
        let ride = source.decoded()
        let text = switch format {
        case .csv: RideLogCSV.document(ride)
        case .json: RideLogJSON.document(ride, appVersion: RideLogExportInfo.appVersion)
        }
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "RideLog", directoryHint: .isDirectory)
            .appending(path: source.rideID.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: fileName, directoryHint: .notDirectory)
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }
}

// Every ride, oldest first, as CSV, JSON and GPX in one zip, with the documents list as CSV when there is one. Each
// ride is fetched in its own model context, converted, written and released before the next, so memory stays flat
// however many rides there are.
nonisolated enum AllRidesExport {
    @concurrent
    static func build(
        container: ModelContainer,
        currencyCode: String,
        progress: @escaping @Sendable (RideLogArchive.Progress) -> Void
    ) async throws -> URL {
        let ids = try rideIDs(in: container)
        let directory = FileManager.default.temporaryDirectory.appending(path: "RideLogArchive", directoryHint: .isDirectory)
        let day = Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let url = try await RideLogArchive.build(
            rideCount: ids.count,
            folderName: "Kestrel rides \(day)",
            in: directory,
            appVersion: RideLogExportInfo.appVersion,
            documentsCSV: try documentsCSV(in: container, currencyCode: currencyCode),
            loadRide: { index in try loadRide(id: ids[index], container: container) },
            progress: progress
        )
        // Counts only: nothing from the rides is logged.
        RideLogExportInfo.logger.info("Exported \(ids.count, privacy: .public) rides")
        return url
    }

    // Nil without documents. The records it is made from hold no reference numbers, providers or scans.
    static func documentsCSV(in container: ModelContainer, currencyCode: String) throws -> String? {
        let documents = try ModelContext(container).fetch(FetchDescriptor<BikeDocument>()).map(\.record)
        return documents.isEmpty ? nil : DocumentCSV.plain(documents, currencyCode: currencyCode)
    }

    static func rideIDs(in container: ModelContainer) throws -> [UUID] {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<Ride>(sortBy: [SortDescriptor(\.startDate)])
        descriptor.propertiesToFetch = [\.id, \.startDate]
        return try context.fetch(descriptor).map(\.id)
    }

    static func loadRide(id: UUID, container: ModelContainer) throws -> RideLogRide? {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let ride = try context.fetch(descriptor).first else { return nil }
        let source = RideLogSource(rideID: ride.id, summary: RideLogRide(ride: ride), compressedSamples: ride.samples)
        return source.decoded()
    }
}

nonisolated extension RideLogRide {
    // Every stored statistic; samples are added by `RideLogSource.decoded()`. Called on the main actor for one
    // ride and in a background model context for the archive.
    init(ride: Ride) {
        self.init(
            name: ride.name,
            kind: ride.rawKind,
            startDate: ride.startDate,
            endDate: ride.endDate,
            distanceMetres: ride.distance,
            movingTime: ride.duration,
            averageSpeed: ride.averageSpeed,
            topSpeed: ride.topSpeed,
            best0to60: ride.best0to60,
            maxRPM: ride.maxRPM,
            maxLean: ride.maxLean,
            maxGForce: ride.maxGForce,
            altitudeGain: ride.altitudeGain,
            maxAltitude: ride.maxAltitude,
            averageHeartRate: ride.averageHeartRate,
            maxHeartRate: ride.maxHeartRate,
            phoneMounted: ride.phoneMounted,
            modeChanges: RideModeChange.decode(ride.ridingModeChanges).map {
                RideLogModeChange(date: $0.date, code: Int($0.raw), label: $0.label)
            }
        )
    }
}
