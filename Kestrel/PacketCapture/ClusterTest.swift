import BikeProtocol
import Foundation

// The cluster display investigation from docs/project-plan.md. Each step only builds packets for the log;
// nothing reaches a real cluster until BLEBikeService exists.
enum ClusterTest: String, CaseIterable, Identifiable {
    case arrowSweep
    case textLimits
    case networkSweep

    struct Step: Hashable {
        let value: String
        let detail: String
        let packets: [Packet]
    }

    static let textSamples: [(name: String, text: String)] = [
        ("Uppercase", "ABCDEFGHIJKLMNOPQ"),
        ("Lowercase", "abcdefghijklmnopq"),
        ("Digits", "01234567890123456"),
        ("Symbols", "!@#$%&*()-+=/?.,:"),
        ("Accented", "ÀÉÎÕÜÇÑßØÅàéîõüçñ"),
        ("Hindi", "नमस्ते पुणे बायपास मार्ग दाएँ मुड़ें"),
    ]

    var id: Self { self }

    var title: String {
        switch self {
        case .arrowSweep: "Arrow ID sweep"
        case .textLimits: "Text limits"
        case .networkSweep: "Network byte sweep"
        }
    }

    var summary: String {
        switch self {
        case .arrowSweep: "Navigation packet with pictogram ID 0 to 255."
        case .textLimits: "Text rows of 1 to 17 characters: letters, digits, symbols, accented and Hindi."
        case .networkSweep: "Phone status packet with the network-type byte (byte 11) set to 0 to 255, checksum recalculated."
        }
    }

    func steps(at date: Date = .now, calendar: Calendar = .current) -> [Step] {
        switch self {
        case .arrowSweep:
            return (0...255).map { id in
                let message = NavigationMessage(pictogramID: UInt8(id))
                return Step(value: Packet.byteHex(UInt8(id)), detail: "Pictogram \(id)", packets: [message.packet])
            }
        case .textLimits:
            return Self.textSamples.flatMap { sample in
                (1...TextRowMessage.characterLimit).map { length in
                    let text = String(sample.text.prefix(length))
                    return Step(value: "\(length)", detail: "\(sample.name): \(text)", packets: TextRowMessage(text: text).packets)
                }
            }
        case .networkSweep:
            let now = PhoneStatusMessage(date: date, calendar: calendar)
            return (0...255).map { byte in
                var message = now
                message.networkType = UInt8(byte)
                return Step(value: Packet.byteHex(UInt8(byte)), detail: "Network byte \(byte)", packets: [message.packet])
            }
        }
    }
}

extension PhoneStatusMessage {
    init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.hour, .minute, .day, .month, .year], from: date)
        self.init(
            hour: UInt8(parts.hour ?? 0),
            minute: UInt8(parts.minute ?? 0),
            day: UInt8(parts.day ?? 1),
            month: UInt8(parts.month ?? 1),
            year: UInt16(parts.year ?? 2026)
        )
    }
}
