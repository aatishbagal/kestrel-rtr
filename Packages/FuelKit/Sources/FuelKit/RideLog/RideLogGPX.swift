import Foundation

// The ride's track as plain GPX 1.1: positions, elevation and time only. The output matches the app's
// earlier GPX export byte for byte. Bike data is not added as GPX extensions: readers that validate
// against the GPX schema can reject unknown elements, and the CSV and JSON files carry that data.
public enum RideLogGPX {
    public static func document(name: String, samples: [RideLogSample]) -> String {
        let points = samples.filter(\.hasLocation)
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

    public static func hasTrack(_ samples: [RideLogSample]) -> Bool {
        samples.contains(where: \.hasLocation)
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

// File names for exported rides: the ride's name with the characters file systems reject replaced by
// hyphens (the GPX export's rules), or the start date and time when nothing is left.
public enum RideLogFileName {
    static let maximumLength = 80

    public static func sanitized(_ name: String) -> String? {
        let unsafe = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.newlines).union(.controlCharacters)
        var cleaned = name.unicodeScalars.map { unsafe.contains($0) ? "-" : String($0) }.joined()
            .trimmingCharacters(in: .whitespaces)
        // A leading dot would hide the file.
        while cleaned.hasPrefix(".") {
            cleaned.removeFirst()
        }
        cleaned = String(cleaned.prefix(maximumLength)).trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? nil : cleaned
    }

    // "<name>" or "2030-01-01 12.00" in the given time zone.
    public static func base(name: String, startDate: Date, timeZone: TimeZone = .current) -> String {
        sanitized(name) ?? stamp(startDate, timeZone: timeZone)
    }

    // "2030-01-01 12.00 <name>", which sorts by date in the archive.
    static func archiveBase(name: String, startDate: Date, timeZone: TimeZone) -> String {
        let stamp = stamp(startDate, timeZone: timeZone)
        return sanitized(name).map { "\(stamp) \($0)" } ?? stamp
    }

    static func stamp(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func two(_ value: Int?) -> String {
            let value = value ?? 0
            return value < 10 ? "0\(value)" : String(value)
        }
        return "\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day)) \(two(parts.hour)).\(two(parts.minute))"
    }
}
