import Foundation

public enum ImportDateFormat: String, CaseIterable, Hashable, Sendable, Identifiable {
    // 2030-01-31, also with a time (2030-01-31T19:00:00+05:30).
    case iso
    // 31/01/2030, 31.01.2030 or 31-01-30.
    case dayFirst
    // 01/31/2030.
    case monthFirst

    public var id: Self { self }

    public var title: String {
        switch self {
        case .iso: "Year first (2030-01-31)"
        case .dayFirst: "Day first (31/01/2030)"
        case .monthFirst: "Month first (01/31/2030)"
        }
    }
}

public enum ImportTimeFormat: String, CaseIterable, Hashable, Sendable, Identifiable {
    case twelveHour
    case twentyFourHour

    public var id: Self { self }

    public var title: String {
        switch self {
        case .twelveHour: "12 hour (7:00 PM)"
        case .twentyFourHour: "24 hour (19:00)"
        }
    }
}

// The decimal mark; the other of dot and comma is taken as the thousands separator.
public enum ImportDecimalMark: String, CaseIterable, Hashable, Sendable, Identifiable {
    case dot
    case comma

    public var id: Self { self }

    public var title: String {
        switch self {
        case .dot: "1,234.5"
        case .comma: "1.234,5"
        }
    }

    var decimal: Character { self == .dot ? "." : "," }
    var grouping: Character { self == .dot ? "," : "." }
}

public enum OdometerUnit: String, CaseIterable, Hashable, Sendable, Identifiable {
    case kilometres
    case miles

    public var id: Self { self }

    public var title: String {
        switch self {
        case .kilometres: "Kilometres"
        case .miles: "Miles"
        }
    }

    // Exact: the international mile is 1.609344 km.
    public static let kilometresPerMile = 1.609_344

    public func kilometres(_ value: Double) -> Double {
        switch self {
        case .kilometres: value
        case .miles: value * Self.kilometresPerMile
        }
    }
}

public enum VolumeUnit: String, CaseIterable, Hashable, Sendable, Identifiable {
    case litres
    case usGallons
    case ukGallons

    public var id: Self { self }

    public var title: String {
        switch self {
        case .litres: "Litres"
        case .usGallons: "US gallons"
        case .ukGallons: "UK gallons"
        }
    }

    // Exact by definition: the US gallon is 231 cubic inches, the UK gallon 4.54609 litres.
    public static let litresPerUSGallon = 3.785_411_784
    public static let litresPerUKGallon = 4.546_09

    public func litres(_ value: Double) -> Double {
        switch self {
        case .litres: value
        case .usGallons: value * Self.litresPerUSGallon
        case .ukGallons: value * Self.litresPerUKGallon
        }
    }
}

public enum ImportNumber: Hashable, Sendable {
    case empty
    case value(Double)
    case negative
    case unreadable
}

// Reading the text of one cell.
public enum ImportValues {
    // A number with its currency symbols, unit letters and spaces stripped, and grouping removed. A minus
    // sign or brackets mark a negative value, which is never accepted.
    public static func number(_ text: String, decimalMark: ImportDecimalMark) -> ImportNumber {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard let first = trimmed.firstIndex(where: \.isASCIIDigit), let last = trimmed.lastIndex(where: \.isASCIIDigit) else {
            return .unreadable
        }
        var start = first
        if start > trimmed.startIndex, trimmed[trimmed.index(before: start)] == decimalMark.decimal {
            start = trimmed.index(before: start)
        }
        let prefix = trimmed[..<start]
        let suffix = trimmed[trimmed.index(after: last)...]
        if prefix.contains("-") || prefix.contains("\u{2212}") || (prefix.contains("(") && suffix.contains(")")) {
            return .negative
        }
        guard !prefix.contains(where: \.isASCIIDigit), !suffix.contains(where: { $0 == "." || $0 == "," }) else { return .unreadable }

        let grouping: Set<Character> = [" ", "\u{00A0}", "\u{202F}", "\u{2009}", "'", "\u{2019}", decimalMark.grouping]
        var digits = ""
        var seenDecimal = false
        for character in trimmed[start...last] {
            if character.isASCIIDigit {
                digits.append(character)
            } else if character == decimalMark.decimal {
                guard !seenDecimal else { return .unreadable }
                seenDecimal = true
                digits.append(".")
            } else if grouping.contains(character) {
                guard !seenDecimal else { return .unreadable }
            } else {
                return .unreadable
            }
        }
        return Double(digits).map(ImportNumber.value) ?? .unreadable
    }

    // A date, with a time when the cell holds one (after a space, or ISO 8601 with a "T"). Uses the time
    // column's text when given. Nil when the text is not a real date in the given format.
    public static func date(
        _ text: String,
        time timeText: String? = nil,
        format: ImportDateFormat,
        timeFormat: ImportTimeFormat,
        calendar: Calendar
    ) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if format == .iso, trimmed.contains("T"), let full = isoTimestamp(trimmed) {
            return full
        }
        let datePart = trimmed.prefix { !$0.isWhitespace }
        let rest = trimmed.dropFirst(datePart.count).trimmingCharacters(in: .whitespaces)
        let parts = datePart.split { $0 == "-" || $0 == "/" || $0 == "." }.map(String.init)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCIIDigit) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }

        var components = DateComponents()
        switch format {
        case .iso:
            guard parts[0].count == 4 else { return nil }
            (components.year, components.month, components.day) = (numbers[0], numbers[1], numbers[2])
        case .dayFirst, .monthFirst:
            guard parts[2].count == 4 || parts[2].count == 2, parts[0].count <= 2, parts[1].count <= 2 else { return nil }
            let year = parts[2].count == 2 ? 2000 + numbers[2] : numbers[2]
            components.year = year
            components.day = format == .dayFirst ? numbers[0] : numbers[1]
            components.month = format == .dayFirst ? numbers[1] : numbers[0]
        }

        let clockText = [rest, timeText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""].first { !$0.isEmpty }
        if let clockText {
            guard let clock = time(clockText, format: timeFormat) else { return nil }
            (components.hour, components.minute, components.second) = (clock.hour, clock.minute, clock.second)
        } else {
            // A date with no time is placed at midday, so no time zone moves it to another day.
            components.hour = 12
        }
        guard let date = calendar.date(from: components) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == components.year, check.month == components.month, check.day == components.day else { return nil }
        return date
    }

    // "7:00 PM", "7:00PM", "7:00 p.m.", "19:00" or "19:00:30". With AM or PM the 12-hour rules apply,
    // whichever format is chosen: 12 AM is midnight and 12 PM is noon. Without it, 12-hour times are refused.
    public static func time(_ text: String, format: ImportTimeFormat) -> (hour: Int, minute: Int, second: Int)? {
        let lowered = text.lowercased().replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)
        var clock = lowered
        var meridiem: String?
        for suffix in ["am", "pm"] where lowered.hasSuffix(suffix) {
            meridiem = suffix
            clock = String(lowered.dropLast(2)).trimmingCharacters(in: .whitespaces)
        }
        let parts = clock.split(separator: ":").map(String.init)
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.count <= 2 && $0.allSatisfy(\.isASCIIDigit) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        var hour = numbers[0]
        let minute = numbers[1]
        let second = numbers.count == 3 ? numbers[2] : 0
        guard (0...59).contains(minute), (0...59).contains(second) else { return nil }
        if let meridiem {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (meridiem == "pm" ? 12 : 0)
        } else {
            guard format == .twentyFourHour, (0...23).contains(hour) else { return nil }
        }
        return (hour, minute, second)
    }

    public static func flag(_ text: String) -> Bool? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ImportVocabulary.trueValues.contains(value) { return true }
        if ImportVocabulary.falseValues.contains(value) || value.isEmpty { return false }
        return nil
    }

    // The full tank and missed previous fill values a fill type cell stands for. Nil when not recognised.
    public static func fillType(_ text: String) -> (isFullTank: Bool, missedPreviousFill: Bool)? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.isEmpty || ImportVocabulary.fullValues.contains(value) { return (true, false) }
        if ImportVocabulary.partialValues.contains(value) { return (false, false) }
        if ImportVocabulary.breakValues.contains(value) { return (true, true) }
        return nil
    }

    private static func isoTimestamp(_ text: String) -> Date? {
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = options
            if let date = formatter.date(from: text) {
                return date
            }
        }
        return nil
    }
}

extension Character {
    var isASCIIDigit: Bool {
        isASCII && isNumber
    }
}
