import Foundation

// Every ride as CSV, JSON and GPX in one folder with a README, zipped with Foundation's file coordination.
// Rides are loaded, written and released one at a time, so hundreds of long rides never sit in memory together.
public enum RideLogArchive {
    public struct Progress: Sendable, Equatable {
        public let completed: Int
        public let total: Int
    }

    public enum ArchiveError: Error, Equatable {
        case noRides
        case zipFailed
    }

    // Writes `<folderName>/` in `directory`, zips it to `<folderName>.zip` and removes the folder. An earlier
    // export with the same name is replaced. `loadRide` is called once per index, oldest ride first; a nil
    // result skips that ride. Cancelling stops between rides and leaves no files behind. The documents list, when
    // given, is added as it is; scans are never part of an export.
    @concurrent
    public static func build(
        rideCount: Int,
        folderName: String,
        in directory: URL,
        appVersion: String,
        timeZone: TimeZone = .current,
        documentsCSV: String? = nil,
        loadRide: @Sendable (Int) async throws -> RideLogRide?,
        progress: @Sendable (Progress) -> Void = { _ in }
    ) async throws -> URL {
        guard rideCount > 0 || documentsCSV != nil else { throw ArchiveError.noRides }
        let fileManager = FileManager.default
        let folder = directory.appending(path: folderName, directoryHint: .isDirectory)
        let zip = directory.appending(path: "\(folderName).zip", directoryHint: .notDirectory)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try? fileManager.removeItem(at: folder)
        try? fileManager.removeItem(at: zip)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: folder) }

        try Data(readme(appVersion: appVersion).utf8).write(to: folder.appending(path: "README.txt"), options: .atomic)
        if let documentsCSV {
            try Data(documentsCSV.utf8).write(to: folder.appending(path: DocumentCSV.fileName), options: .atomic)
        }
        progress(Progress(completed: 0, total: rideCount))
        var usedNames: Set<String> = []
        for index in 0..<rideCount {
            try Task.checkCancellation()
            if let ride = try await loadRide(index) {
                let base = uniqueName(
                    RideLogFileName.archiveBase(name: ride.name, startDate: ride.startDate, timeZone: timeZone),
                    in: &usedNames
                )
                try write(ride, base: base, to: folder, appVersion: appVersion)
            }
            progress(Progress(completed: index + 1, total: rideCount))
        }
        try Task.checkCancellation()
        try zipFolder(folder, to: zip)
        return zip
    }

    static func write(_ ride: RideLogRide, base: String, to folder: URL, appVersion: String) throws {
        try Data(RideLogCSV.document(ride).utf8).write(to: folder.appending(path: "\(base).csv"), options: .atomic)
        try Data(RideLogJSON.document(ride, appVersion: appVersion).utf8)
            .write(to: folder.appending(path: "\(base).json"), options: .atomic)
        let samples = ride.sortedSamples
        if RideLogGPX.hasTrack(samples) {
            try Data(RideLogGPX.document(name: ride.name, samples: samples).utf8)
                .write(to: folder.appending(path: "\(base).gpx"), options: .atomic)
        }
    }

    static func uniqueName(_ base: String, in used: inout Set<String>) -> String {
        var name = base
        var number = 2
        while used.contains(name.lowercased()) {
            name = "\(base) \(number)"
            number += 1
        }
        used.insert(name.lowercased())
        return name
    }

    // Reading a folder for uploading makes the system zip it into a temporary file, valid only inside the block.
    static func zipFolder(_ folder: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { zipped in
            do {
                try FileManager.default.copyItem(at: zipped, to: destination)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError {
            throw error
        }
        guard FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) else {
            throw ArchiveError.zipFailed
        }
    }

    // Describes the files only. No ride, rider or bike details.
    public static func readme(appVersion: String) -> String {
        let columns = RideLogColumns.all.enumerated().map { index, column in
            "  \(index + 1). \(column.key): \(column.description)"
        }
        let lines = [
            "Kestrel ride logs",
            "",
            "Exported by Kestrel \(appVersion). Each ride has up to three files, named after the ride's start date",
            "and time (in the phone's time zone) and its name:",
            "",
            "  .csv   One row per recorded sample, oldest first.",
            "  .json  The ride's summary, its riding mode changes and the same samples (format \"\(RideLogJSON.format)\",",
            "         schema version \(RideLogJSON.schemaVersion)).",
            "  .gpx   The route for map apps. Missing when the ride has no GPS positions.",
            "",
            "\(DocumentCSV.fileName) lists your bike's documents, when you have any: \(DocumentCSV.header.joined(separator: ", ")).",
            "Document numbers, providers and the text of notes are left out. Scans are never exported.",
            "",
            "Times are UTC (ISO 8601). Numbers use a dot for decimals. Speeds are km/h, distances and altitude",
            "metres. Empty CSV cells and JSON nulls are values that were not recorded.",
            "",
            "Sample columns, in this order (CSV header and JSON samples.columns):",
        ] + columns + [
            "",
            "The files contain your routes and ride data. They do not contain the bike's identity, its Bluetooth",
            "traffic, your rider name or any account details.",
        ]
        return lines.joined(separator: "\n") + "\n"
    }
}
