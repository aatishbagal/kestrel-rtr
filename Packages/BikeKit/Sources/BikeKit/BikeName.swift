import Foundation

// The owner's name for the bike. It is shown on this device only and never sent to the bike, logged or exported.
public enum BikeName {
    public static let maximumLength = 24

    // Trimmed, on one line and at most 24 characters. Nil when nothing is left, which means the default name.
    public static func cleaned(_ input: String) -> String? {
        let line = input.components(separatedBy: .newlines).joined(separator: " ")
        let name = limited(line.trimmingCharacters(in: .whitespaces)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    // The same limit while typing, with spaces left alone so that a second word can be typed.
    public static func limited(_ input: String) -> String {
        String(input.prefix(maximumLength))
    }
}
