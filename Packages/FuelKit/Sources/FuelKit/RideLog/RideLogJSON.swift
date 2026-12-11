import Foundation

// A ride as one JSON object with stable keys in a fixed order. Samples are compact: a `columns` list (the
// same as the CSV header) and one array per sample. Missing values are null. See docs/EXPORT.md.
public enum RideLogJSON {
    public static let format = "kestrel-ride-log"
    public static let schemaVersion = 1

    public static func document(_ ride: RideLogRide, appVersion: String) -> String {
        let samples = ride.sortedSamples
        let rows = RideLogColumns.rows(for: ride)
        var json = JSONText()
        json.open("{")
        json.member("format", .string(format))
        json.member("schema_version", .integer(schemaVersion))
        json.member("app_version", .string(appVersion))
        json.key("ride")
        json.open("{")
        json.member("name", .string(ride.name))
        json.member("kind", .string(ride.kind))
        json.member("start_utc", .string(RideLogText.timestamp(ride.startDate)))
        json.member("end_utc", .string(RideLogText.timestamp(ride.endDate)))
        json.member("elapsed_s", .decimal(ride.endDate.timeIntervalSince(ride.startDate), places: 3))
        json.member("moving_time_s", .decimal(ride.movingTime, places: 3))
        json.member("distance_m", .decimal(ride.distanceMetres, places: 1))
        json.member("average_speed_kmh", .decimal(ride.averageSpeed, places: 2))
        json.member("top_speed_kmh", .decimal(ride.topSpeed, places: 2))
        json.member("max_rpm", .integer(ride.maxRPM))
        json.member("best_0_to_60_s", ride.best0to60.map { .decimal($0, places: 2) } ?? .null)
        json.member("max_lean_deg", ride.maxLean.map { .decimal($0, places: 1) } ?? .null)
        json.member("max_g", ride.maxGForce.map { .decimal($0, places: 3) } ?? .null)
        json.member("altitude_gain_m", ride.altitudeGain.map { .decimal($0, places: 1) } ?? .null)
        json.member("max_altitude_m", ride.maxAltitude.map { .decimal($0, places: 1) } ?? .null)
        json.member("average_heart_rate_bpm", ride.averageHeartRate.map(JSONText.Value.integer) ?? .null)
        json.member("max_heart_rate_bpm", ride.maxHeartRate.map(JSONText.Value.integer) ?? .null)
        json.member("phone_mounted", .bool(ride.phoneMounted))
        json.member("sample_count", .integer(samples.count))
        json.close("}")

        json.key("mode_changes")
        json.open("[")
        for change in ride.sortedModeChanges {
            json.element(inline: [
                ("time_utc", .string(RideLogText.timestamp(change.date))),
                ("mode", change.label.map(JSONText.Value.string) ?? .null),
                ("mode_code", .integer(change.code)),
            ])
        }
        json.close("]")

        json.key("samples")
        json.open("{")
        json.member("columns", .raw("[" + RideLogColumns.keys.map(JSONText.quoted).joined(separator: ",") + "]"))
        json.key("rows")
        json.open("[")
        for row in rows {
            json.element(.raw(array(row)))
        }
        json.close("]")
        json.close("}")

        let heartRates = samples.compactMap { sample in sample.heartRate.map { (sample.timestamp, $0) } }
        if !heartRates.isEmpty {
            let values = heartRates.map(\.1)
            let total = values.reduce(0, +)
            json.key("heart_rate")
            json.open("{")
            json.member("average_bpm", .decimal(Double(total) / Double(values.count), places: 1))
            json.member("min_bpm", .integer(values.min() ?? 0))
            json.member("max_bpm", .integer(values.max() ?? 0))
            json.member("sample_count", .integer(values.count))
            json.member("columns", .raw(#"["time_utc","heart_rate_bpm"]"#))
            json.key("rows")
            json.open("[")
            for (date, bpm) in heartRates {
                json.element(.raw("[" + JSONText.quoted(RideLogText.timestamp(date)) + "," + String(bpm) + "]"))
            }
            json.close("]")
            json.close("}")
        }
        json.close("}")
        return json.text + "\n"
    }

    private static func array(_ row: [RideLogColumns.Cell]) -> String {
        "[" + row.map { cell in
            switch cell {
            case .text(let value): JSONText.quoted(value)
            case .number(let value): value
            case .empty: "null"
            }
        }.joined(separator: ",") + "]"
    }
}

// A small JSON writer that keeps keys in the order they are written, two spaces per level.
struct JSONText {
    enum Value {
        case string(String)
        case integer(Int)
        case decimal(Double, places: Int)
        case bool(Bool)
        case null
        case raw(String)

        var text: String {
            switch self {
            case .string(let value): JSONText.quoted(value)
            case .integer(let value): String(value)
            case .decimal(let value, let places): RideLogText.decimal(value, places: places) ?? "null"
            case .bool(let value): value ? "true" : "false"
            case .null: "null"
            case .raw(let value): value
            }
        }
    }

    private(set) var text = ""
    private var depth = 0
    private var needsComma = false
    private var afterKey = false

    mutating func open(_ bracket: String) {
        prefix()
        text += bracket
        depth += 1
        needsComma = false
    }

    mutating func close(_ bracket: String) {
        depth -= 1
        if needsComma {
            newline()
        }
        text += bracket
        needsComma = true
    }

    mutating func key(_ name: String) {
        prefix()
        text += Self.quoted(name) + ": "
        afterKey = true
    }

    mutating func member(_ name: String, _ value: Value) {
        key(name)
        element(value)
    }

    mutating func element(_ value: Value) {
        prefix()
        text += value.text
        needsComma = true
    }

    mutating func element(inline members: [(String, Value)]) {
        element(.raw("{" + members.map { Self.quoted($0.0) + ": " + $0.1.text }.joined(separator: ", ") + "}"))
    }

    private mutating func prefix() {
        if afterKey {
            afterKey = false
            return
        }
        if needsComma {
            text += ","
        }
        if depth > 0 {
            newline()
        }
    }

    private mutating func newline() {
        text += "\n" + String(repeating: "  ", count: depth)
    }

    static func quoted(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case let control where control.value < 0x20:
                result += String(format: "\\u%04x", control.value)
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}
