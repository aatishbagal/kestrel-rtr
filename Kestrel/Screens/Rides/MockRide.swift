import Foundation

// Milestone 2 placeholder only. Delete this file when milestone 6 introduces the SwiftData Ride model; do not extend it.
struct MockRide: Identifiable, Hashable {
    enum Kind {
        case auto
        case sortie
    }

    let id = UUID()
    let kind: Kind
    let name: String
    let date: Date
    let distance: Double
    let duration: TimeInterval
}

extension MockRide {
    static let samples: [MockRide] = [
        sample(.sortie, daysAgo: 3, hour: 8, minute: 50, kilometres: 10.3, seconds: 1979),
        sample(.sortie, daysAgo: 11, hour: 6, minute: 15, kilometres: 42.7, seconds: 4870),
        sample(.sortie, daysAgo: 36, hour: 19, minute: 31, kilometres: 5.1, seconds: 785),
        sample(.auto, daysAgo: 1, hour: 19, minute: 4, kilometres: 5.1, seconds: 857),
        sample(.auto, daysAgo: 2, hour: 9, minute: 12, kilometres: 12.8, seconds: 1843),
        sample(.auto, daysAgo: 4, hour: 18, minute: 40, kilometres: 3.4, seconds: 611),
        sample(.auto, daysAgo: 9, hour: 13, minute: 5, kilometres: 21.6, seconds: 2955),
        sample(.auto, daysAgo: 33, hour: 8, minute: 22, kilometres: 7.9, seconds: 1320),
        sample(.auto, daysAgo: 41, hour: 21, minute: 47, kilometres: 1.2, seconds: 248),
        sample(.auto, daysAgo: 52, hour: 17, minute: 58, kilometres: 64.3, seconds: 6412),
    ]

    private static func sample(_ kind: Kind, daysAgo: Int, hour: Int, minute: Int, kilometres: Double, seconds: TimeInterval) -> MockRide {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
        let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        let prefix = kind == .sortie ? "Sortie" : "Ride"
        return MockRide(
            kind: kind,
            name: "\(prefix) · \(date.formatted(date: .omitted, time: .shortened))",
            date: date,
            distance: kilometres * 1000,
            duration: seconds
        )
    }
}
