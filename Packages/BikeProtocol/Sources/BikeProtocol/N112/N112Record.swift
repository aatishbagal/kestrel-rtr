// N112 (service 5500) inbound records. Tags, lengths and decoding follow the official app's N112 parser
// and are unverified on the RTR 200 4V. See docs/PROTOCOL.md.
public enum N112Tag: UInt8, CaseIterable, Hashable, Sendable {
    case speed = 0x41
    case tlTr = 0x54
    case odometer = 0x4F
    case fuel = 0x46
    case serviceReminder = 0x44
    case warning = 0x45
    case rpm = 0x52
    case averageSpeed = 0x5A
    case topSpeed = 0x49
    case bestZeroToSixty = 0x51
    case gear = 0x50
    case locationTag = 0x42
    case handlebarButton = 0x59
    case lean = 0x4C
    case clusterEvent = 0x57
    case textJ = 0x4A
    case textK = 0x4B
    case serviceDue = 0x53
    case uniqueID = 0x55
    case distanceToEmpty = 0x43
    // Community claim only: a heartbeat the official parser does not handle.
    case heartbeat = 0x56

    public var recordLength: Int {
        switch self {
        case .tlTr, .fuel, .warning, .gear, .locationTag, .handlebarButton, .lean, .clusterEvent, .serviceDue, .heartbeat: 2
        case .speed, .serviceReminder, .rpm, .averageSpeed, .topSpeed, .bestZeroToSixty, .distanceToEmpty: 3
        case .odometer: 5
        case .uniqueID: 9
        case .textJ, .textK: 19
        }
    }
}

public enum N112DistanceUnit: Hashable, Sendable {
    case kilometres
    case miles
    case unknown(UInt8)

    public static let kilometresPerMile = 1 / 0.621371

    public init(flag: UInt8) {
        self = switch flag {
        case 0: .kilometres
        case 1: .miles
        default: .unknown(flag)
        }
    }

    public var flag: UInt8 {
        switch self {
        case .kilometres: 0
        case .miles: 1
        case .unknown(let flag): flag
        }
    }

    func toKilometres(_ value: Double) -> Double? {
        switch self {
        case .kilometres: value
        case .miles: value * Self.kilometresPerMile
        case .unknown: nil
        }
    }
}

public struct N112Speed: Hashable, Sendable {
    public static let noReading: UInt8 = 0xFF

    public let raw: UInt8
    public let unit: N112DistanceUnit

    public init(raw: UInt8, unit: N112DistanceUnit) {
        self.raw = raw
        self.unit = unit
    }

    public var isNoReading: Bool { raw == Self.noReading }

    public var kilometresPerHour: Double? {
        isNoReading ? nil : unit.toKilometres(Double(raw))
    }
}

public struct N112Odometer: Hashable, Sendable {
    // The official app reads the raw value as tenths of the displayed unit. One community driver reads
    // whole kilometres instead. Unconfirmed on this bike until compared with the cluster's odometer.
    public static let rawUnitsPerKilometre = 10.0

    public let raw: UInt32
    public let unit: N112DistanceUnit

    public init(raw: UInt32, unit: N112DistanceUnit) {
        self.raw = raw
        self.unit = unit
    }

    public func kilometres(rawUnitsPerKilometre scale: Double = Self.rawUnitsPerKilometre) -> Double? {
        unit.toKilometres(Double(raw) / scale)
    }
}

public enum N112Record: Hashable, Sendable {
    case speed(N112Speed)
    case rpm(Int)
    case gear(Int)
    case odometer(N112Odometer)
    case fuel(rawBars: UInt8?)
    case distanceToEmpty(Int)
    case topSpeed(kilometresPerHour: Int)
    case averageSpeed(N112Speed)
    case warning(UInt8)
    case handlebarButton(UInt8)
    case raw(tag: N112Tag, bytes: [UInt8])

    public static let neutralGear = 0
    public static let fuelNoReading: UInt8 = 0xFF

    // bytes includes the tag and is exactly tag.recordLength long.
    init(tag: N112Tag, bytes: [UInt8]) {
        let b = bytes
        self = switch tag {
        case .speed: .speed(N112Speed(raw: b[1], unit: N112DistanceUnit(flag: b[2])))
        case .rpm: .rpm(Int(b[1]) << 8 | Int(b[2]))
        case .gear: .gear(Int(b[1]))
        case .odometer: .odometer(N112Odometer(raw: UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3]), unit: N112DistanceUnit(flag: b[4])))
        case .fuel: .fuel(rawBars: b[1] == Self.fuelNoReading ? nil : b[1])
        case .distanceToEmpty: .distanceToEmpty(Int(b[1]) << 8 | Int(b[2]))
        case .topSpeed: .topSpeed(kilometresPerHour: Int(b[1]))
        case .averageSpeed: .averageSpeed(N112Speed(raw: b[1], unit: N112DistanceUnit(flag: b[2])))
        case .warning: .warning(b[1])
        case .handlebarButton: .handlebarButton(b[1])
        default: .raw(tag: tag, bytes: bytes)
        }
    }
}
