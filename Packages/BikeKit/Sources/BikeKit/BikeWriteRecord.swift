import BikeProtocol
import Foundation

// The only payloads Kestrel may write to the bike, approved for prompt 3.3. Each is built by a 3.1
// N112 builder; there is no way to write arbitrary bytes. Every byte is unverified on the RTR 200 4V.
// riderNameSetting (prompt 3.7) carries the owner's validated name and is sent only from the Settings
// screen's confirmed action, never by the write trial, the opening sequence or any automatic path.
// phoneStatus (prompt 3.8) carries a PhoneStatus, which cannot hold a value outside 58 SS BB 00 00 CC with
// SS 0 to 4, BB 0 to 5 and CC 0 to 3.
public enum BikeWriteRecord: Hashable, Sendable {
    case deviceName
    case phoneStatus(PhoneStatus)
    case start
    case time(BikeClockTime)
    case riderName
    case riderNameSetting(RiderName)

    public static let deviceNameText = "Kestrel"
    public static let riderNameText = "Rider"

    public var bytes: [UInt8] {
        switch self {
        case .deviceName: N112Builders.deviceName(Self.deviceNameText)
        case .phoneStatus(let status): N112Builders.phoneStatus(status)
        case .start: N112Builders.startTelemetry
        case .time(let clock): clock.bytes
        case .riderName: N112Builders.riderName(Self.riderNameText)
        case .riderNameSetting(let name): N112Builders.riderName(name)
        }
    }

    // The owner's name never reaches a log, a session or an export: its bytes are zeroed here and shown as
    // XX at maskedOffsets. Every other record is logged as sent.
    public var maskedOffsets: Set<Int> {
        guard case .riderNameSetting(let name) = self else { return [] }
        return Set(1...name.count)
    }

    public var loggedBytes: [UInt8] {
        BikeIdentifierMask.masked(bytes, at: maskedOffsets)
    }

    // "M record (rider name, 5 characters)" for the owner's name; the step code otherwise.
    public var loggedTitle: String {
        guard case .riderNameSetting(let name) = self else { return step.code }
        return "M record (rider name, \(name.count) characters)"
    }

    public var step: BikeWriteStep {
        switch self {
        case .deviceName: .deviceName
        case .phoneStatus: .phoneStatus
        case .start: .start
        case .time: .time
        case .riderName, .riderNameSetting: .riderName
        }
    }
}

// The phone-status network byte the trial may send: 0 is the official app's N112 helper on a 5G phone,
// 3 is one community driver's choice for 5G. Signal 0 and battery 4, as in the community capture of the
// official app's opening sequence.
public enum BikeTrialNetworkClass: UInt8, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case zero = 0
    case three = 3

    public var id: Self { self }

    public var networkClass: PhoneNetworkClass {
        switch self {
        case .zero: .none
        case .three: .fourG
        }
    }

    public var phoneStatus: PhoneStatus {
        PhoneStatus(signal: 0, networkClass: networkClass) ?? .standard
    }
}

public struct BikeClockTime: Hashable, Sendable {
    public let hour: Int
    public let minute: Int
    public let bytes: [UInt8]

    public init?(hour: Int, minute: Int) {
        guard let bytes = N112Builders.time(hour: hour, minute: minute) else { return nil }
        self.hour = hour
        self.minute = minute
        self.bytes = bytes
    }

    public init?(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = parts.hour, let minute = parts.minute else { return nil }
        self.init(hour: hour, minute: minute)
    }
}

// The write trial's steps, in the only order they may be sent.
public enum BikeWriteStep: Int, CaseIterable, Comparable, Hashable, Sendable, Identifiable, Codable {
    case deviceName
    case phoneStatus
    case start
    case time
    case riderName

    public static let phoneStatusRepeats = 3

    public var id: Self { self }

    public var code: String {
        switch self {
        case .deviceName: "V"
        case .phoneStatus: "X"
        case .start: "START"
        case .time: "H"
        case .riderName: "M"
        }
    }

    public var title: String {
        "Send \(code)"
    }

    public var previous: Self? {
        Self(rawValue: rawValue - 1)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// The step's records, frozen when the confirmation is shown so that exactly the bytes shown are sent.
public struct BikeWritePlan: Hashable, Sendable {
    public let step: BikeWriteStep
    public let records: [BikeWriteRecord]
    // The write trial's class choice, for its X step only. Nil for every opening sequence step.
    public let networkClass: BikeTrialNetworkClass?

    // A write trial step.
    init?(step: BikeWriteStep, networkClass: BikeTrialNetworkClass, at date: Date, calendar: Calendar) {
        self.init(step: step, trialClass: networkClass, phoneStatus: networkClass.phoneStatus, at: date, calendar: calendar)
    }

    // An opening sequence step, whose X carries the values resolved from the settings.
    init?(step: BikeWriteStep, phoneStatus: PhoneStatus, at date: Date, calendar: Calendar) {
        self.init(step: step, trialClass: nil, phoneStatus: phoneStatus, at: date, calendar: calendar)
    }

    private init?(step: BikeWriteStep, trialClass: BikeTrialNetworkClass?, phoneStatus: PhoneStatus, at date: Date, calendar: Calendar) {
        self.step = step
        networkClass = step == .phoneStatus ? trialClass : nil
        switch step {
        case .deviceName: records = [.deviceName]
        case .phoneStatus: records = Array(repeating: .phoneStatus(phoneStatus), count: BikeWriteStep.phoneStatusRepeats)
        case .start: records = [.start]
        case .time:
            guard let clock = BikeClockTime(date, calendar: calendar) else { return nil }
            records = [.time(clock)]
        case .riderName: records = [.riderName]
        }
    }

    // The class byte of this step's X records, or nil for any other step.
    public var sentNetworkClass: PhoneNetworkClass? {
        guard case .phoneStatus(let status) = records.first else { return nil }
        return status.networkClass
    }
}

public enum BikeWriteOrigin: String, Hashable, Sendable, Codable {
    case writeTrial
    case openingSequence
    case riderNameSetting
    case phoneStatusTest
}

public enum BikeWriteType: Hashable, Sendable {
    case withoutResponse
    case withResponse
}

public enum BikeWriteError: Error, Hashable, Sendable {
    case characteristicNotAllowed(BikeCharacteristicID)
    case writeTypeNotAllowed
    case realSourceNotActive
    case notConnected
    case notifyNotConfirmed
    case characteristicMissing
    case notReady
    case trialStopped
    case notLive
    case busy
    case tooSoon
    case phoneStatusTooSoon

    public var message: String {
        switch self {
        case .characteristicNotAllowed(let id): "Refused: writing to \(id.characteristic) is not allowed. Only 5502 may be written."
        case .writeTypeNotAllowed: "Refused: only write without response is allowed."
        case .realSourceNotActive: "Refused: the real bike source is not selected."
        case .notConnected: "Refused: the bike is not connected."
        case .notifyNotConfirmed: "Refused: notifications on 5501 are not confirmed yet."
        case .characteristicMissing: "Refused: the bike has no 5502 characteristic that accepts write without response."
        case .notReady: "CoreBluetooth is not ready to send a write without response. Nothing was sent or queued."
        case .trialStopped: "Refused: the write trial stopped after an earlier error. Reconnect to start again."
        case .notLive: "Refused: the bike is connected but its data has not started yet."
        case .busy: "Refused: another write to the bike is in progress."
        case .tooSoon: "Refused: wait 10 seconds after a send before sending again."
        case .phoneStatusTooSoon: "Refused: wait 1.5 seconds between phone status sends."
        }
    }
}

// The single characteristic and write type the bike may receive. Checked by BLEBikeService and again by
// the transport before any byte reaches CoreBluetooth.
public enum BikeWritePolicy {
    public static let characteristic = BikeCharacteristicID(service: BLEBikeService.n112Service, characteristic: "00005502-D102-11E1-9B23-000240198212")

    public static func validate(_ target: BikeCharacteristicID, type: BikeWriteType) throws(BikeWriteError) {
        guard target == characteristic else { throw .characteristicNotAllowed(target) }
        guard type == .withoutResponse else { throw .writeTypeNotAllowed }
    }
}
