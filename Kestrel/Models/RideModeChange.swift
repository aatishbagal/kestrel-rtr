import BikeProtocol
import Foundation

// A riding mode the bike reported during a ride, from heartbeat 56: the raw byte and its label (nil when
// the value is unknown). The first entry is the mode when recording started, the rest are changes.
nonisolated struct RideModeChange: Codable, Equatable, Sendable {
    let date: Date
    let raw: UInt8
    let label: String?

    init(date: Date, mode: RidingMode) {
        self.date = date
        raw = mode.raw
        label = mode.title
    }

    var mode: RidingMode {
        RidingMode(raw: raw)
    }

    static func encode(_ changes: [RideModeChange]) -> Data? {
        guard !changes.isEmpty else { return nil }
        return try? JSONEncoder().encode(changes)
    }

    static func decode(_ data: Data?) -> [RideModeChange] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([RideModeChange].self, from: data)) ?? []
    }
}
