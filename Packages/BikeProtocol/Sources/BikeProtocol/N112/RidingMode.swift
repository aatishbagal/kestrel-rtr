// The riding mode, from byte 1 of heartbeat record 56 (owner answer in R.3, re/handoff/FINDINGS_3.md):
// 01 Urban and 02 Sport are confirmed; 03 Rain is named by elimination and not yet confirmed on the dash.
// The value changes within a connection when the rider changes mode. Any other value is kept as unknown and
// never given a name. The idle RPM follows the mode slowly, so the heartbeat is the only source of the mode.
public enum RidingMode: Hashable, Sendable {
    case urban
    case sport
    case rain
    case unknown(UInt8)

    public init(raw: UInt8) {
        self = switch raw {
        case 0x01: .urban
        case 0x02: .sport
        case 0x03: .rain
        default: .unknown(raw)
        }
    }

    public var raw: UInt8 {
        switch self {
        case .urban: 0x01
        case .sport: 0x02
        case .rain: 0x03
        case .unknown(let raw): raw
        }
    }

    // The plain label for a known mode; nil when the value is unknown, which is shown as no mode.
    public var title: String? {
        switch self {
        case .urban: "Urban"
        case .sport: "Sport"
        case .rain: "Rain"
        case .unknown: nil
        }
    }

    public var isKnown: Bool {
        title != nil
    }
}

extension N112Record {
    // The riding mode a heartbeat record carries. Nil for every other record.
    public var ridingMode: RidingMode? {
        guard case .raw(.heartbeat, let bytes) = self, bytes.count >= N112Tag.heartbeat.recordLength else { return nil }
        return RidingMode(raw: bytes[1])
    }
}
