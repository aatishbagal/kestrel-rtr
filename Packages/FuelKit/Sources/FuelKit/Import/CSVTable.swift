import Foundation

// One row of a CSV file under its header. Short rows read as empty cells; extra cells are ignored.
public struct CSVRow: Hashable, Sendable {
    // The row's position in the file, counting the header as row 1, as a spreadsheet would number it.
    public var number: Int
    public var cells: [String]

    public init(number: Int, cells: [String]) {
        self.number = number
        self.cells = cells
    }

    public subscript(column: Int?) -> String {
        guard let column, cells.indices.contains(column) else { return "" }
        return cells[column].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// A delimited text file read as RFC 4180 describes: quoted cells, doubled quotes inside them, line breaks
// inside quoted cells, CRLF or LF line ends and a leading byte order mark. Nothing in the file is trusted:
// ragged rows, stray quotes and an unclosed quote are all read without failing.
public struct CSVTable: Hashable, Sendable {
    public enum Delimiter: String, CaseIterable, Sendable {
        case comma = ","
        case semicolon = ";"
        case tab = "\t"

        var scalar: Unicode.Scalar {
            switch self {
            case .comma: ","
            case .semicolon: ";"
            case .tab: "\t"
            }
        }
    }

    public var delimiter: Delimiter
    public var header: [String]
    // Rows with at least one non-empty cell, in file order.
    public var rows: [CSVRow]
    // The file ended inside a quoted cell, so its last row may hold more than one row's text.
    public var endsInsideQuotes: Bool

    // Text from a file's bytes: UTF-8 (with or without a byte order mark), UTF-16 with a byte order mark, or
    // else Windows Latin 1, which accepts any bytes.
    public static func decode(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(3))
        if bytes.count >= 2, (bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF) {
            return String(data: data, encoding: .utf16)
        }
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
    }

    // Nil when the text holds no header row.
    public static func parse(_ text: String, delimiter: Delimiter? = nil) -> CSVTable? {
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" {
            scalars.removeFirst()
        }
        let delimiter = delimiter ?? detectDelimiter(scalars)
        let (records, endsInsideQuotes) = records(scalars, delimiter: delimiter.scalar)
        let numbered = records.enumerated().filter { _, cells in
            cells.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        guard let first = numbered.first else { return nil }
        let header = first.element.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let rows = numbered.dropFirst().map { index, cells in CSVRow(number: index + 1, cells: cells) }
        return CSVTable(delimiter: delimiter, header: header, rows: rows, endsInsideQuotes: endsInsideQuotes)
    }

    // The candidate seen most often outside quotes in the first row; a comma when none is seen.
    static func detectDelimiter(_ scalars: [Unicode.Scalar]) -> Delimiter {
        var counts: [Delimiter: Int] = [:]
        var inQuotes = false
        for scalar in scalars {
            if scalar == "\"" {
                inQuotes.toggle()
            } else if !inQuotes, scalar == "\n" || scalar == "\r" {
                if counts.values.contains(where: { $0 > 0 }) { break }
            } else if !inQuotes, let delimiter = Delimiter.allCases.first(where: { $0.scalar == scalar }) {
                counts[delimiter, default: 0] += 1
            }
        }
        return Delimiter.allCases.max { (counts[$0] ?? 0) < (counts[$1] ?? 0) }.flatMap { (counts[$0] ?? 0) > 0 ? $0 : nil } ?? .comma
    }

    private static func records(_ scalars: [Unicode.Scalar], delimiter: Unicode.Scalar) -> ([[String]], Bool) {
        var records: [[String]] = []
        var record: [String] = []
        var field = String.UnicodeScalarView()
        var inQuotes = false
        var wasQuoted = false
        var index = 0

        func endField() {
            record.append(String(field))
            field = String.UnicodeScalarView()
            wasQuoted = false
        }

        while index < scalars.count {
            let scalar = scalars[index]
            if inQuotes {
                if scalar == "\"" {
                    if index + 1 < scalars.count, scalars[index + 1] == "\"" {
                        field.append("\"")
                        index += 2
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(scalar)
                }
                index += 1
                continue
            }
            switch scalar {
            case "\"" where !wasQuoted && field.allSatisfy({ $0 == " " }):
                // An opening quote, allowing spaces before it.
                field = String.UnicodeScalarView()
                inQuotes = true
                wasQuoted = true
            case delimiter:
                endField()
            case "\r", "\n":
                endField()
                records.append(record)
                record = []
                if scalar == "\r", index + 1 < scalars.count, scalars[index + 1] == "\n" {
                    index += 1
                }
            default:
                // Text after a closing quote, or a quote inside an unquoted cell, is kept as written.
                field.append(scalar)
            }
            index += 1
        }
        if inQuotes || !field.isEmpty || !record.isEmpty {
            endField()
            records.append(record)
        }
        return (records, inQuotes)
    }
}
