import Foundation

// What the app tells its widgets, controls and their intents. It holds the parked location and pinned places, so it
// stays in the app group container on this device: never logged, exported or synced. Its dates are never drawn.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public struct Location: Codable, Hashable, Sendable {
        public var name: String
        public var latitude: Double
        public var longitude: Double

        public init(name: String, latitude: Double, longitude: Double) {
            self.name = name
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    public struct PinnedPlace: Codable, Hashable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var latitude: Double
        public var longitude: Double

        public init(id: UUID, name: String, latitude: Double, longitude: Double) {
            self.id = id
            self.name = name
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    // The recorder's state together with the ride's kind.
    public enum Recording: String, Codable, Hashable, Sendable {
        case idle
        case ride
        case sortie
    }

    // Distance in metres, as rides store it. The start lets a reader notice that the week is over.
    public struct Week: Codable, Hashable, Sendable {
        public var start: Date
        public var distance: Double
        public var rideCount: Int

        public init(start: Date, distance: Double, rideCount: Int) {
            self.start = start
            self.distance = distance
            self.rideCount = rideCount
        }
    }

    // Version 2 added the theme. Older files are still read, with Red as their theme.
    public static let currentVersion = 2
    public static let maxPinnedPlaces = 8
    public static let fuelBarCount = 8

    public private(set) var version: Int
    public var parked: Location?
    public private(set) var fuelBars: Int?
    public private(set) var fuelReadAt: Date?
    public private(set) var odometerKm: Int?
    public var recording: Recording
    public var week: Week?
    public private(set) var pinned: [PinnedPlace]
    public var theme: Theme

    // The odometer keeps whole kilometres, which is what is shown, so it does not rewrite the file every few metres.
    public init(
        parked: Location? = nil,
        fuelBars: Int? = nil,
        fuelReadAt: Date? = nil,
        odometerKm: Double? = nil,
        recording: Recording = .idle,
        week: Week? = nil,
        pinned: [PinnedPlace] = [],
        theme: Theme = .red
    ) {
        version = Self.currentVersion
        self.parked = parked
        self.fuelBars = fuelBars.flatMap { (1...Self.fuelBarCount).contains($0) ? $0 : nil }
        self.fuelReadAt = self.fuelBars == nil ? nil : fuelReadAt
        self.odometerKm = odometerKm.flatMap { $0.isFinite && $0 >= 0 ? Int($0) : nil }
        self.recording = recording
        self.week = week
        self.pinned = Array(pinned.prefix(Self.maxPinnedPlaces))
        self.theme = theme
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        parked = try container.decodeIfPresent(Location.self, forKey: .parked)
        fuelBars = try container.decodeIfPresent(Int.self, forKey: .fuelBars)
        fuelReadAt = try container.decodeIfPresent(Date.self, forKey: .fuelReadAt)
        odometerKm = try container.decodeIfPresent(Int.self, forKey: .odometerKm)
        recording = try container.decode(Recording.self, forKey: .recording)
        week = try container.decodeIfPresent(Week.self, forKey: .week)
        pinned = try container.decode([PinnedPlace].self, forKey: .pinned)
        theme = try container.decodeIfPresent(Theme.self, forKey: .theme) ?? .red
    }

    // Whether a bike has ever been seen: each of these needs one.
    public var hasBikeData: Bool {
        parked != nil || fuelBars != nil || odometerKm != nil
    }

    public func pinnedPlaces(for ids: [UUID]) -> [PinnedPlace] {
        ids.compactMap { id in pinned.first { $0.id == id } }
    }

    // The pin a control navigates to: the chosen one, or while none was chosen the one named Home.
    public func destination(chosen id: UUID?) -> PinnedPlace? {
        guard let id else {
            return pinned.first { $0.name.trimmingCharacters(in: .whitespaces).lowercased() == "home" }
        }
        return pinned.first { $0.id == id }
    }

    // The same fuel read again at a later time shows nothing new.
    func showsTheSame(as other: WidgetSnapshot) -> Bool {
        var copy = self
        copy.fuelReadAt = other.fuelReadAt
        return copy == other
    }
}

public extension WidgetSnapshot.Week {
    // Weeks start on Monday, whatever the device's calendar setting.
    static func start(containing date: Date, calendar: Calendar = .current) -> Date {
        var calendar = calendar
        calendar.firstWeekday = 2
        return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    static func end(startingAt start: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 24 * 3600)
    }

    static func summary(of rides: [(start: Date, distance: Double)], at now: Date, calendar: Calendar = .current) -> Self {
        let start = start(containing: now, calendar: calendar)
        let end = end(startingAt: start, calendar: calendar)
        let inWeek = rides.filter { $0.start >= start && $0.start < end }
        return Self(start: start, distance: inWeek.reduce(0) { $0 + $1.distance }, rideCount: inWeek.count)
    }

    // A snapshot written last week says nothing about this one.
    func current(at now: Date, calendar: Calendar = .current) -> Self {
        let thisWeek = Self.start(containing: now, calendar: calendar)
        return start == thisWeek ? self : Self(start: thisWeek, distance: 0, rideCount: 0)
    }
}
