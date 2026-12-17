import FuelKit
import Foundation

nonisolated enum GPXExporter {
    // The formatter lives in FuelKit with the other ride log exports; its output is unchanged.
    static func document(name: String, samples: [RideSample]) -> String {
        RideLogGPX.document(name: name, samples: samples.map(RideLogSample.init))
    }

    static func write(name: String, rideID: UUID, samples: [RideSample]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "GPX", directoryHint: .isDirectory)
            .appending(path: rideID.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: fileName(for: name), directoryHint: .notDirectory)
        try Data(document(name: name, samples: samples).utf8).write(to: url, options: .atomic)
        return url
    }

    static func fileName(for name: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters)
        let cleaned = name.unicodeScalars.map { unsafe.contains($0) ? "-" : String($0) }.joined()
            .trimmingCharacters(in: .whitespaces)
        return "\(cleaned.isEmpty ? "Ride" : cleaned).gpx"
    }
}
