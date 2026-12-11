import Foundation

// Developer mode hides everything meant only for development and testing (demo data, the Developer screen
// and its tools) unless the owner switches it on. It is a runtime setting rather than a build flag, so an
// installed release build can still reach the tools for field tests.

// Counts taps on the version row in About. The seventh tap in a row turns Developer mode on; a pause longer
// than `resetInterval` starts the count again.
public struct DeveloperModeTapCounter: Sendable, Equatable {
    public enum Result: Sendable, Equatable {
        case counting(remaining: Int)
        case turnedOn
        case alreadyOn
    }

    public static let requiredTaps = 7
    public static let resetInterval: TimeInterval = 3

    public private(set) var count = 0
    private var lastTap: Date?

    public init() {}

    public mutating func tap(at date: Date, isOn: Bool) -> Result {
        if isOn {
            reset()
            return .alreadyOn
        }
        if let lastTap, date.timeIntervalSince(lastTap) > Self.resetInterval {
            count = 0
        }
        lastTap = date
        count += 1
        guard count >= Self.requiredTaps else {
            return .counting(remaining: Self.requiredTaps - count)
        }
        reset()
        return .turnedOn
    }

    public mutating func reset() {
        count = 0
        lastTap = nil
    }
}

// Which bike source Kestrel may use. Demo data is only ever chosen explicitly, in Developer mode.
public enum BikeSourceRule {
    // The source to use at launch and whenever Developer mode changes. Without Developer mode it is always
    // the real bike, whatever was stored; with it, the stored choice, and the real bike when none was stored.
    public static func effective(stored: BikeSource?, isDeveloperModeOn: Bool) -> BikeSource {
        guard isDeveloperModeOn else { return .real }
        return stored ?? .real
    }

    // Whether a switch Kestrel makes on its own (the connection manager's fallback to demo data when there
    // is no usable Bluetooth, or after the bike is forgotten) may go ahead. Outside Developer mode Kestrel
    // stays on the real bike and shows the real state instead.
    public static func allowsAutomaticSwitch(to source: BikeSource, isDeveloperModeOn: Bool) -> Bool {
        source == .real || isDeveloperModeOn
    }
}
