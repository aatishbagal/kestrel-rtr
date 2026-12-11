import Foundation

// The sample columns shared by the CSV file and the JSON `samples.rows`, in their fixed order. Append new
// columns at the end; never reorder or rename, as spreadsheets and scripts depend on the positions.
public enum RideLogColumns {
    public struct Column: Sendable {
        public let key: String
        public let description: String
    }

    public static let all: [Column] = [
        Column(key: "time_utc", description: "Sample time, ISO 8601 in UTC with milliseconds"),
        Column(key: "elapsed_s", description: "Seconds since the ride's first sample"),
        Column(key: "latitude", description: "Degrees, WGS 84; empty without a GPS fix"),
        Column(key: "longitude", description: "Degrees, WGS 84; empty without a GPS fix"),
        Column(key: "altitude_m", description: "Metres above sea level"),
        Column(key: "speed_kmh", description: "Speed as the app shows it: the bike's, or GPS when the bike was not connected"),
        Column(key: "gps_speed_kmh", description: "Speed from GPS"),
        Column(key: "bike_speed_kmh", description: "Speed reported by the bike"),
        Column(key: "rpm", description: "Engine revolutions per minute"),
        Column(key: "gear", description: "Gear reported by the bike; 0 is neutral"),
        Column(key: "riding_mode", description: "Riding mode name; empty when unknown"),
        Column(key: "riding_mode_code", description: "Riding mode as the byte the bike sent"),
        Column(key: "heart_rate_bpm", description: "Heart rate in beats per minute"),
        Column(key: "course_deg", description: "Direction of travel from GPS, degrees from true north"),
        Column(key: "gps_accuracy_m", description: "Horizontal accuracy of the GPS fix, metres"),
        Column(key: "lean_deg", description: "Lean angle, degrees (phone mounted only)"),
        Column(key: "longitudinal_g", description: "Acceleration along the bike, g (phone mounted only)"),
        Column(key: "lateral_g", description: "Acceleration across the bike, g (phone mounted only)"),
    ]

    public static var keys: [String] {
        all.map(\.key)
    }

    enum Cell: Equatable {
        case text(String)
        case number(String)
        case empty
    }

    // One row per sample, oldest first, with the riding mode in force at each sample's time.
    static func rows(for ride: RideLogRide) -> [[Cell]] {
        let samples = ride.sortedSamples
        let changes = ride.sortedModeChanges
        guard let origin = samples.first?.timestamp else { return [] }
        var changeIndex = -1
        return samples.map { sample in
            while changeIndex + 1 < changes.count, changes[changeIndex + 1].date <= sample.timestamp {
                changeIndex += 1
            }
            let mode = changeIndex >= 0 ? changes[changeIndex] : nil
            return [
                .text(RideLogText.timestamp(sample.timestamp)),
                number(sample.timestamp.timeIntervalSince(origin), places: 3),
                number(sample.latitude, places: 7),
                number(sample.longitude, places: 7),
                number(sample.altitude, places: 1),
                number(sample.speed, places: 2),
                number(sample.gpsSpeed, places: 2),
                number(sample.bikeSpeed, places: 2),
                integer(sample.rpm),
                integer(sample.gear),
                mode?.label.map(Cell.text) ?? .empty,
                integer(mode?.code),
                integer(sample.heartRate),
                number(sample.course, places: 1),
                number(sample.horizontalAccuracy, places: 1),
                number(sample.leanAngle, places: 1),
                number(sample.longitudinalG, places: 3),
                number(sample.lateralG, places: 3),
            ]
        }
    }

    static func number(_ value: Double?, places: Int) -> Cell {
        value.flatMap { RideLogText.decimal($0, places: places) }.map(Cell.number) ?? .empty
    }

    static func integer(_ value: Int?) -> Cell {
        value.map { .number(String($0)) } ?? .empty
    }
}

// Locale-free text for the exports: dots for decimals, no grouping, UTC times.
enum RideLogText {
    private static let timestampStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt)
    private static let scales: [Int64] = [1, 10, 100, 1_000, 10_000, 100_000, 1_000_000, 10_000_000, 100_000_000]

    static func timestamp(_ date: Date) -> String {
        date.formatted(timestampStyle)
    }

    // Rounded to at most `places` decimals with trailing zeros dropped; nil for infinity and NaN, which
    // neither CSV readers nor JSON accept.
    static func decimal(_ value: Double, places: Int) -> String? {
        guard value.isFinite else { return nil }
        let places = min(max(places, 0), scales.count - 1)
        let scale = scales[places]
        let scaled = (abs(value) * Double(scale)).rounded()
        guard scaled < 9e15 else { return String(value) }
        let units = Int64(scaled)
        guard units != 0 else { return "0" }
        var text = String(units / scale)
        let fraction = units % scale
        if fraction != 0 {
            var digits = String(fraction)
            digits = String(repeating: "0", count: places - digits.count) + digits
            while digits.hasSuffix("0") {
                digits.removeLast()
            }
            text += "." + digits
        }
        return value < 0 ? "-" + text : text
    }
}
