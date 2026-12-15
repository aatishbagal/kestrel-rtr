// The name the cluster greets the rider with, sent as the M record (4D, the ASCII text, 24). The cluster
// stores it and keeps it across ignition cycles, so it is sent only when the owner asks for it.
//
// The text is personal: description, debugDescription and reflection never show it, only its length, so it
// cannot reach a log or an export by accident. Use text only to build the record or to show it to the owner.
public struct RiderName: Hashable, Sendable {
    // 16 is the limit the official app applies. 11 is the length the cluster is known to have accepted on the
    // owner's bike; nothing longer has been tried there.
    public static let maximumLength = 16

    public enum Problem: Error, Hashable, Sendable {
        case empty
        case tooLong(count: Int)
        case forbiddenCharacters

        public var message: String {
            switch self {
            case .empty: "Enter a name."
            case .tooLong: "Use \(RiderName.maximumLength) characters or fewer."
            case .forbiddenCharacters: "Use letters, digits and single spaces only."
            }
        }
    }

    public let text: String

    // Trims spaces at both ends and collapses repeated spaces, then accepts ASCII letters, digits and single
    // spaces only. The terminator ($), control characters and everything else are refused, never replaced.
    public init(validating input: String) throws(Problem) {
        let normalized = Self.normalized(input)
        guard !normalized.isEmpty else { throw .empty }
        guard normalized.unicodeScalars.allSatisfy(Self.isAllowed) else { throw .forbiddenCharacters }
        guard normalized.unicodeScalars.count <= Self.maximumLength else { throw .tooLong(count: normalized.unicodeScalars.count) }
        text = normalized
    }

    public static func validate(_ input: String) -> Result<RiderName, Problem> {
        Result { () throws(Problem) in try RiderName(validating: input) }
    }

    // Spaces at both ends removed and runs of spaces collapsed to one. Nothing else is changed here.
    public static func normalized(_ input: String) -> String {
        var result = ""
        var lastWasSpace = false
        for scalar in input.unicodeScalars {
            if scalar == " " {
                if !lastWasSpace, !result.isEmpty {
                    result.unicodeScalars.append(scalar)
                }
                lastWasSpace = true
            } else {
                result.unicodeScalars.append(scalar)
                lastWasSpace = false
            }
        }
        if result.unicodeScalars.last == " " {
            result.unicodeScalars.removeLast()
        }
        return result
    }

    // The character count the counter shows, after normalising.
    public static func count(of input: String) -> Int {
        normalized(input).unicodeScalars.count
    }

    public var count: Int {
        text.unicodeScalars.count
    }

    public var asciiBytes: [UInt8] {
        text.unicodeScalars.map { UInt8($0.value) }
    }

    private static func isAllowed(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x20: true
        default: false
        }
    }
}

extension RiderName: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "rider name, \(count) characters"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["count": count])
    }
}

extension N112Builders {
    // 4D, the name's ASCII bytes, then the 24 terminator. Built only from a validated name.
    public static func riderName(_ name: RiderName) -> [UInt8] {
        [riderNameTag] + name.asciiBytes + [terminator]
    }
}
