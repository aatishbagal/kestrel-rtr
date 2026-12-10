import BikeProtocol
import Foundation

// Prompt 3.8: the values the X record carries to the cluster. The settings decide them; the defaults keep
// 58 00 04 00 00 00. X is written only by the opening sequence (three times, once per connection) and by one
// tap of the Developer screen's phone status test. Nothing refreshes it, resends it or retries it.

// Reads the phone's current radio access technology (a CTRadioAccessTechnology value) when asked, and
// nothing else: no carrier, SIM or subscriber information. The value is mapped to a class straight away and
// never logged, stored or exported.
@MainActor
public protocol PhoneNetworkReading: AnyObject {
    func currentRadioAccessTechnology() -> String?
}

// iOS gives apps no signal strength, so the bars are a fixed value chosen by the owner, or off (0).
public enum ClusterSignalBarsSetting: Int, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case off = 0
    case one = 1
    case two = 2
    case three = 3
    case four = 4

    public var id: Self { self }

    public var title: String {
        self == .off ? "Off" : "\(rawValue)"
    }
}

public enum ClusterNetworkTypeSetting: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case off
    case automatic

    public var id: Self { self }

    public var title: String {
        switch self {
        case .off: "Off"
        case .automatic: "Automatic"
        }
    }
}

// The X values for one connection, with where each came from, for the log and the export.
public struct ResolvedPhoneStatus: Hashable, Sendable {
    public enum Source: String, Hashable, Sendable, Codable {
        case setting
        case automatic
    }

    public static let standard = ResolvedPhoneStatus(status: .standard, signalBars: .off, networkType: .off, fiveGPolicy: .standard)

    public let status: PhoneStatus
    public let signalBars: ClusterSignalBarsSetting
    public let networkType: ClusterNetworkTypeSetting
    public let fiveGPolicy: FiveGNetworkPolicy

    public var signalSource: Source { .setting }

    public var networkClassSource: Source {
        networkType == .automatic ? .automatic : .setting
    }

    // The technology is read only when the network type is Automatic, and only through readTechnology.
    public static func resolve(
        signalBars: ClusterSignalBarsSetting,
        networkType: ClusterNetworkTypeSetting,
        fiveGPolicy: FiveGNetworkPolicy,
        readTechnology: () -> String?
    ) -> ResolvedPhoneStatus {
        let networkClass: PhoneNetworkClass = switch networkType {
        case .off: .none
        case .automatic: PhoneNetworkClass(radioAccessTechnology: readTechnology(), fiveG: fiveGPolicy)
        }
        let status = PhoneStatus(signal: signalBars.rawValue, networkClass: networkClass) ?? .standard
        return ResolvedPhoneStatus(status: status, signalBars: signalBars, networkType: networkType, fiveGPolicy: fiveGPolicy)
    }

    // "signal 2, battery 4, class 3 (signal: setting 2; battery: fixed; class: automatic, 5G policy showAsFourG)"
    public var logText: String {
        let signal = "signal: setting \(signalBars.title)"
        let networkClass = switch networkType {
        case .off: "class: setting Off"
        case .automatic: "class: automatic, 5G policy \(fiveGPolicy.rawValue)"
        }
        return "\(status.summary) (\(signal); battery: fixed; \(networkClass))"
    }
}

public struct ClusterPhoneStatusSettings: Sendable {
    public let signalBarsKey: String
    public let networkTypeKey: String
    public let fiveGPolicyKey: String

    public init(signalBarsKey: String, networkTypeKey: String, fiveGPolicyKey: String) {
        self.signalBarsKey = signalBarsKey
        self.networkTypeKey = networkTypeKey
        self.fiveGPolicyKey = fiveGPolicyKey
    }

    public static let standard = ClusterPhoneStatusSettings(
        signalBarsKey: "bike.clusterPhoneStatus.signalBars",
        networkTypeKey: "bike.clusterPhoneStatus.networkType",
        fiveGPolicyKey: "bike.clusterPhoneStatus.fiveGPolicy"
    )

    public func signalBars(in defaults: UserDefaults) -> ClusterSignalBarsSetting {
        (defaults.object(forKey: signalBarsKey) as? Int).flatMap(ClusterSignalBarsSetting.init(rawValue:)) ?? .off
    }

    public func networkType(in defaults: UserDefaults) -> ClusterNetworkTypeSetting {
        defaults.string(forKey: networkTypeKey).flatMap(ClusterNetworkTypeSetting.init(rawValue:)) ?? .off
    }

    public func fiveGPolicy(in defaults: UserDefaults) -> FiveGNetworkPolicy {
        defaults.string(forKey: fiveGPolicyKey).flatMap(FiveGNetworkPolicy.init(rawValue:)) ?? .standard
    }

    @MainActor
    public func resolve(in defaults: UserDefaults, network: (any PhoneNetworkReading)?) -> ResolvedPhoneStatus {
        ResolvedPhoneStatus.resolve(
            signalBars: signalBars(in: defaults),
            networkType: networkType(in: defaults),
            fiveGPolicy: fiveGPolicy(in: defaults),
            readTechnology: { network?.currentRadioAccessTechnology() }
        )
    }

    // The class for the phone's network right now, with the owner's 5G policy. Reads the technology once.
    @MainActor
    public func currentNetworkClass(in defaults: UserDefaults, network: (any PhoneNetworkReading)?) -> PhoneNetworkClass {
        PhoneNetworkClass(radioAccessTechnology: network?.currentRadioAccessTechnology(), fiveG: fiveGPolicy(in: defaults))
    }
}

// What the owner saw on the dash, ticked by hand.
public enum ClusterSignalBarsSighting: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case unknown
    case none
    case one
    case two
    case three
    case four

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unknown: "Unknown"
        case .none: "None"
        case .one: "1"
        case .two: "2"
        case .three: "3"
        case .four: "4"
        }
    }
}

public enum ClusterNetworkTypeSighting: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case unknown
    case none
    case twoG
    case threeG
    case fourG
    case fiveG
    case other

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unknown: "Unknown"
        case .none: "None"
        case .twoG: "2G"
        case .threeG: "3G"
        case .fourG: "4G"
        case .fiveG: "5G"
        case .other: "Other"
        }
    }
}

public enum BluetoothIconMoment: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case unknown
    case afterConnect
    case afterV
    case afterX
    case afterStart

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unknown: "Unknown"
        case .afterConnect: "Connect"
        case .afterV: "V"
        case .afterX: "X"
        case .afterStart: "START"
        }
    }
}

public struct PhoneStatusObservation: Hashable, Sendable, Codable {
    public var signalBars = ClusterSignalBarsSighting.unknown
    public var networkType = ClusterNetworkTypeSighting.unknown
    public var bluetoothIconSeenAfter = BluetoothIconMoment.unknown

    public init(
        signalBars: ClusterSignalBarsSighting = .unknown,
        networkType: ClusterNetworkTypeSighting = .unknown,
        bluetoothIconSeenAfter: BluetoothIconMoment = .unknown
    ) {
        self.signalBars = signalBars
        self.networkType = networkType
        self.bluetoothIconSeenAfter = bluetoothIconSeenAfter
    }
}

// One tap of the Developer screen's phone status test.
public struct PhoneStatusTestSend: Hashable, Sendable, Identifiable {
    public let id: Int
    public let date: Date
    public let status: PhoneStatus
    public let accepted: Bool
    public let outcome: String
    public internal(set) var observation = PhoneStatusObservation()

    public var hex: String {
        Packet.hex(status.bytes)
    }
}

public enum PhoneStatusTest {
    public static let minimumSpacing = Duration.milliseconds(1_500)

    // "Phone status sent: signal 4, battery 4, class 0"
    public static func sentNote(_ status: PhoneStatus) -> String {
        "Phone status sent: \(status.summary)"
    }

    static func mockNote(_ status: PhoneStatus) -> String {
        "\(sentNote(status)), to the mock bike only. Nothing reached a real bike."
    }

    static func refusedNote(_ status: PhoneStatus, _ error: BikeWriteError) -> String {
        "Phone status not sent (\(status.summary)). \(error.message)"
    }

    static func isTooSoon(lastSentAt: Date?, now: Date) -> Bool {
        guard let lastSentAt else { return false }
        return now.timeIntervalSince(lastSentAt) < minimumSpacing.timeInterval
    }
}

extension BLEBikeService {
    // The opening sequence's X values from the settings, reading the phone's network only when Automatic.
    public func resolvedPhoneStatus() -> ResolvedPhoneStatus {
        phoneStatusSettings.resolve(in: defaults, network: phoneNetwork)
    }

    // For the Developer test's "Use current phone network": reads once, sends nothing.
    public func currentPhoneNetworkClass() -> PhoneNetworkClass {
        phoneStatusSettings.currentNetworkClass(in: defaults, network: phoneNetwork)
    }

    // Why the Developer test cannot send now, or nil when it can.
    public var phoneStatusTestRefusal: BikeWriteError? {
        guard isActive else { return .realSourceNotActive }
        guard phase == .connected, openSession != nil else { return .notConnected }
        guard hasReceivedRecord else { return .notLive }
        guard sendingStep == nil, activeWindow == nil, !isOpeningSequenceActive else { return .busy }
        guard !PhoneStatusTest.isTooSoon(lastSentAt: lastPhoneStatusTestAt, now: clock.now()) else { return .phoneStatusTooSoon }
        return nil
    }

    // Exactly one X write to 5502 per call. Never queued, repeated or retried.
    public func sendPhoneStatusTest(_ status: PhoneStatus) throws(BikeWriteError) {
        if let refusal = phoneStatusTestRefusal {
            log(.event, PhoneStatusTest.refusedNote(status, refusal))
            throw refusal
        }
        // Counted from the attempt, so a failed write is not followed by another within the spacing either.
        let now = clock.now()
        lastPhoneStatusTestAt = now
        do {
            try write(.phoneStatus(status), origin: .phoneStatusTest)
        } catch {
            recordPhoneStatusTest(status, at: now, accepted: false, outcome: error.message)
            throw error
        }
        recordPhoneStatusTest(status, at: now, accepted: true, outcome: Self.acceptedOutcome)
    }

    public func setPhoneStatusTestObservation(_ observation: PhoneStatusObservation, test: Int, inSession id: Int) {
        guard let index = trialSessions.firstIndex(where: { $0.id == id }),
              let testIndex = trialSessions[index].phoneStatusTests.firstIndex(where: { $0.id == test }) else { return }
        trialSessions[index].phoneStatusTests[testIndex].observation = observation
    }

    private func recordPhoneStatusTest(_ status: PhoneStatus, at date: Date, accepted: Bool, outcome: String) {
        updateOpenSession { session in
            let send = PhoneStatusTestSend(id: session.phoneStatusTests.count + 1, date: date, status: status, accepted: accepted, outcome: outcome)
            session.phoneStatusTests.append(send)
        }
    }
}
