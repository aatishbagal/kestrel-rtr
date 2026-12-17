// The phone status record (X) as Kestrel may send it to the cluster (prompt 3.8): 58, signal bars, battery
// bars, 00, 00, network class. Missed calls and unread messages are always 00 and cannot be set. Values
// outside the ranges below cannot be built. The layout is from the official app's code; every value other
// than the default is unverified on the RTR 200 4V. See docs/PROTOCOL.md.

// The network class byte. The official app's N112 sender uses 1 for the 2G group, 2 for the 3G group,
// 3 for 4G/LTE and 0 for everything else, 5G included.
public enum PhoneNetworkClass: UInt8, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case none = 0
    case twoG = 1
    case threeG = 2
    case fourG = 3

    public var id: Self { self }

    public var label: String {
        switch self {
        case .none: "none"
        case .twoG: "2G"
        case .threeG: "3G"
        case .fourG: "4G"
        }
    }

    // The class for an iOS radio access technology (CTRadioAccessTechnology*, read by the app). Nil, an
    // empty or unknown value, or no service give none. 5G (NR and NRNSA) follows the owner's policy.
    public init(radioAccessTechnology technology: String?, fiveG: FiveGNetworkPolicy) {
        switch technology {
        case PhoneRadioAccessTechnology.gprs, PhoneRadioAccessTechnology.edge, PhoneRadioAccessTechnology.cdma1x:
            self = .twoG
        case PhoneRadioAccessTechnology.wcdma, PhoneRadioAccessTechnology.hsdpa, PhoneRadioAccessTechnology.hsupa,
             PhoneRadioAccessTechnology.cdmaEVDORev0, PhoneRadioAccessTechnology.cdmaEVDORevA,
             PhoneRadioAccessTechnology.cdmaEVDORevB, PhoneRadioAccessTechnology.eHRPD:
            self = .threeG
        case PhoneRadioAccessTechnology.lte:
            self = .fourG
        case PhoneRadioAccessTechnology.nr, PhoneRadioAccessTechnology.nrNSA:
            self = fiveG.networkClass
        default:
            self = .none
        }
    }
}

// What the cluster gets when the phone is on 5G. There is no 5G class in the official app's sender.
public enum FiveGNetworkPolicy: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    // Class 3, one community driver's choice after seeing a blank indicator. Unverified on this cluster.
    case showAsFourG
    // Class 0, what the official app sends on a 5G phone.
    case showNothing

    public static let standard = FiveGNetworkPolicy.showAsFourG

    public var id: Self { self }

    public var networkClass: PhoneNetworkClass {
        switch self {
        case .showAsFourG: .fourG
        case .showNothing: .none
        }
    }
}

// The values of CoreTelephony's CTRadioAccessTechnology constants, so the mapping stays pure and testable.
public enum PhoneRadioAccessTechnology {
    public static let gprs = "CTRadioAccessTechnologyGPRS"
    public static let edge = "CTRadioAccessTechnologyEdge"
    public static let cdma1x = "CTRadioAccessTechnologyCDMA1x"
    public static let wcdma = "CTRadioAccessTechnologyWCDMA"
    public static let hsdpa = "CTRadioAccessTechnologyHSDPA"
    public static let hsupa = "CTRadioAccessTechnologyHSUPA"
    public static let cdmaEVDORev0 = "CTRadioAccessTechnologyCDMAEVDORev0"
    public static let cdmaEVDORevA = "CTRadioAccessTechnologyCDMAEVDORevA"
    public static let cdmaEVDORevB = "CTRadioAccessTechnologyCDMAEVDORevB"
    public static let eHRPD = "CTRadioAccessTechnologyeHRPD"
    public static let lte = "CTRadioAccessTechnologyLTE"
    public static let nr = "CTRadioAccessTechnologyNR"
    public static let nrNSA = "CTRadioAccessTechnologyNRNSA"
}

public struct PhoneStatus: Hashable, Sendable {
    public static let signalRange = 0...4
    public static let batteryRange = 0...5
    // Kestrel does not map the phone's battery: it keeps the 4 the opening sequence has always sent.
    public static let defaultBattery = 4

    // 58 00 04 00 00 00: signal 0, battery 4, class none, as the opening sequence sent before prompt 3.8.
    public static let standard = PhoneStatus(checkedSignal: 0, battery: defaultBattery, networkClass: .none)

    public let signal: Int
    public let battery: Int
    public let networkClass: PhoneNetworkClass

    // Nil for a signal outside 0 to 4 or a battery outside 0 to 5.
    public init?(signal: Int, battery: Int = defaultBattery, networkClass: PhoneNetworkClass = .none) {
        guard Self.signalRange.contains(signal), Self.batteryRange.contains(battery) else { return nil }
        self.init(checkedSignal: signal, battery: battery, networkClass: networkClass)
    }

    // Nil also for a class byte other than 0 to 3.
    public init?(signal: Int, battery: Int, networkClassByte: Int) {
        guard let byte = UInt8(exactly: networkClassByte), let networkClass = PhoneNetworkClass(rawValue: byte) else { return nil }
        self.init(signal: signal, battery: battery, networkClass: networkClass)
    }

    private init(checkedSignal signal: Int, battery: Int, networkClass: PhoneNetworkClass) {
        self.signal = signal
        self.battery = battery
        self.networkClass = networkClass
    }

    public var bytes: [UInt8] {
        N112Builders.phoneStatus(self)
    }

    // "signal 4, battery 4, class 3"
    public var summary: String {
        "signal \(signal), battery \(battery), class \(networkClass.rawValue)"
    }
}

extension N112Builders {
    // 58 SS BB 00 00 CC. The missed-call and unread bytes are always 00.
    public static func phoneStatus(_ status: PhoneStatus) -> [UInt8] {
        [phoneStatusTag, UInt8(status.signal), UInt8(status.battery), 0x00, 0x00, status.networkClass.rawValue]
    }
}
