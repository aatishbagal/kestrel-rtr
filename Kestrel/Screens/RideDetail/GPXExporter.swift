import Foundation

enum GPXExporter {
    static func document(name: String, samples: [RideSample]) -> String {
        let points = samples.filter { $0.latitude != nil && $0.longitude != nil }
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<gpx version="1.1" creator="Kestrel" xmlns="http://www.topografix.com/GPX/1/1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">"#,
            "  <metadata>",
            "    <name>\(escaped(name))</name>",
        ]
        if let first = points.first {
            lines.append("    <time>\(timestamp(first.timestamp))</time>")
        }
        lines += [
            "  </metadata>",
            "  <trk>",
            "    <name>\(escaped(name))</name>",
            "    <trkseg>",
        ]
        for point in points {
            guard let latitude = point.latitude, let longitude = point.longitude else { continue }
            lines.append(#"      <trkpt lat="\#(coordinate(latitude))" lon="\#(coordinate(longitude))">"#)
            if let altitude = point.altitude {
                lines.append("        <ele>\(String(format: "%.1f", altitude))</ele>")
            }
            lines.append("        <time>\(timestamp(point.timestamp))</time>")
            lines.append("      </trkpt>")
        }
        lines += [
            "    </trkseg>",
            "  </trk>",
            "</gpx>",
        ]
        return lines.joined(separator: "\n") + "\n"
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

    private static func coordinate(_ value: Double) -> String {
        String(format: "%.7f", value)
    }

    private static func timestamp(_ date: Date) -> String {
        date.formatted(.iso8601)
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
