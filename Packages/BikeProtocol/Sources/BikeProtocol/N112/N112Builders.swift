// N112 (service 5500) outbound records, built after the official app's N112 sender. Bytes only; nothing
// here sends them. Unverified on the RTR 200 4V. See docs/PROTOCOL.md.
public enum N112NetworkType: Hashable, Sendable, CaseIterable {
    case none
    case twoG
    case threeG
    case lte
    case fiveG
}

public enum N112NetworkPolicy: Hashable, Sendable {
    // The official app's N112 helper: 5G has no case and falls through to 0.
    case officialApp
    // One community driver's choice after an empty indicator on a 5G phone: LTE and 5G both send 3.
    case topClassForLTEAndFiveG

    public static let current = N112NetworkPolicy.officialApp

    public func networkClass(for type: N112NetworkType) -> UInt8 {
        switch (self, type) {
        case (_, .none): 0
        case (_, .twoG): 1
        case (_, .threeG): 2
        case (_, .lte): 3
        case (.officialApp, .fiveG): 0
        case (.topClassForLTEAndFiveG, .fiveG): 3
        }
    }
}

public struct N112PhoneStatus: Hashable, Sendable {
    public static let signalBarRange = 0...4
    public static let batteryBarRange = 0...5

    public var signalBars: Int
    public var batteryBars: Int
    public var missedCalls: Int
    public var unreadMessages: Int
    public var network: N112NetworkType

    public init(signalBars: Int, batteryBars: Int, missedCalls: Int = 0, unreadMessages: Int = 0, network: N112NetworkType) {
        self.signalBars = signalBars
        self.batteryBars = batteryBars
        self.missedCalls = missedCalls
        self.unreadMessages = unreadMessages
        self.network = network
    }

    public static func batteryBars(percent: Int) -> Int {
        switch percent {
        case ..<10: 0
        case 10..<20: 1
        case 20..<40: 2
        case 40..<60: 3
        case 60..<80: 4
        default: 5
        }
    }
}

public enum N112Builders {
    public static let terminator: UInt8 = 0x24
    public static let nameLimit = 16
    public static let defaultDeviceName = "APACHE"
    public static let startTelemetry: [UInt8] = [0x57, 0x11]
    public static let keepAlive: [UInt8] = [0x4C, 0x5B]
    public static let keepAliveIntervalMilliseconds = 2_000

    static let deviceNameTag: UInt8 = 0x56
    static let riderNameTag: UInt8 = 0x4D
    static let phoneStatusTag: UInt8 = 0x58
    static let timeTag: UInt8 = 0x48

    public static func deviceName(_ name: String) -> [UInt8] {
        let trimmed = name.trimmingWhitespace
        return textRecord(tag: deviceNameTag, text: trimmed.isEmpty ? defaultDeviceName : trimmed, limit: nameLimit)
    }

    public static func riderName(_ name: String) -> [UInt8] {
        textRecord(tag: riderNameTag, text: name, limit: nameLimit)
    }

    public static func phoneStatus(_ status: N112PhoneStatus, policy: N112NetworkPolicy = .current) -> [UInt8] {
        [
            phoneStatusTag,
            UInt8(status.signalBars.clamped(to: N112PhoneStatus.signalBarRange)),
            UInt8(status.batteryBars.clamped(to: N112PhoneStatus.batteryBarRange)),
            UInt8(status.missedCalls.clamped(to: 0...255)),
            UInt8(status.unreadMessages.clamped(to: 0...255)),
            policy.networkClass(for: status.network),
        ]
    }

    // Returns nil for an hour outside 0...23 or a minute outside 0...59.
    public static func time(hour: Int, minute: Int) -> [UInt8]? {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        let isPM: UInt8 = hour >= 12 ? 1 : 0
        let twelveHour = hour % 12 == 0 ? 12 : hour % 12
        return [timeTag, UInt8(twelveHour), UInt8(minute), isPM]
    }

    // The official app's order after notify is enabled on 5501.
    public static func openingSequence(
        deviceName name: String,
        status: N112PhoneStatus,
        hour: Int,
        minute: Int,
        riderName rider: String,
        policy: N112NetworkPolicy = .current
    ) -> [[UInt8]]? {
        guard let clock = time(hour: hour, minute: minute) else { return nil }
        let phone = phoneStatus(status, policy: policy)
        let riderRecord = riderName(rider)
        return [deviceName(name), phone, phone, phone, startTelemetry, clock, clock, riderRecord, clock, riderRecord]
    }

    static func textRecord(tag: UInt8, text: String, limit: Int) -> [UInt8] {
        let body = text.unicodeScalars.prefix(limit).map { scalar -> UInt8 in
            let isPrintableASCII = (0x20...0x7E).contains(scalar.value)
            return isPrintableASCII && scalar.value != UInt32(terminator) ? UInt8(scalar.value) : 0x3F
        }
        return [tag] + body + [terminator]
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

private extension String {
    var trimmingWhitespace: String {
        String(drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
    }
}
