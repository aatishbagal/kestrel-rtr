import BikeKit
import Foundation
import Observation

// The last values the bike reported, kept on this device only so Home can show them while parked.
nonisolated struct LastKnownBike: Codable, Hashable, Sendable {
    var odometerKm: Double?
    // When the odometer was last received. Optional so values stored before it existed still decode.
    var odometerReadAt: Date?
    // Bars on the cluster's fuel gauge, 1 to BikeTelemetry.fuelBarCount.
    var fuelBars: Int?
    // Optional so values stored before it existed still decode.
    var fuelReadAt: Date?
    var topSpeedKmh: Int?
    var averageSpeedKmh: Int?
    var seenAt: Date

    var hasValues: Bool {
        odometerKm != nil || fuelBars != nil || topSpeedKmh != nil || averageSpeedKmh != nil
    }

    func merging(_ telemetry: BikeTelemetry, at date: Date) -> LastKnownBike {
        LastKnownBike(
            odometerKm: telemetry.odometerKm ?? odometerKm,
            odometerReadAt: telemetry.odometerKm == nil ? odometerReadAt : date,
            fuelBars: telemetry.fuelBars ?? fuelBars,
            fuelReadAt: telemetry.fuelBars == nil ? fuelReadAt : telemetry.fuelReadAt,
            topSpeedKmh: telemetry.topSpeedKmh ?? topSpeedKmh,
            averageSpeedKmh: telemetry.averageSpeedKmh ?? averageSpeedKmh,
            seenAt: date
        )
    }

    func age(at now: Date) -> TimeInterval {
        max(now.timeIntervalSince(seenAt), 0)
    }
}

// One snapshot per bike source, so mock values never show as the real bike's.
@MainActor
@Observable
final class LastKnownBikeStore {
    static let saveInterval: TimeInterval = 30

    private(set) var values: [BikeSource: LastKnownBike]

    // Called with each odometer value the bike sends, after it is stored.
    @ObservationIgnored var onOdometer: ((BikeSource, Double) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String
    @ObservationIgnored private var lastSaved: Date?

    init(defaults: UserDefaults = .standard, key: String = SettingsKeys.lastKnownBike) {
        self.defaults = defaults
        self.key = key
        values = Self.load(from: defaults, key: key)
    }

    func value(for source: BikeSource) -> LastKnownBike? {
        values[source]
    }

    // Values change several times a second while riding, so they are written at most every 30 s, and
    // always when the bike disconnects.
    func record(_ status: BikeStatus, from source: BikeSource, at date: Date = .now) {
        if let telemetry = status.telemetry {
            let base = values[source] ?? LastKnownBike(seenAt: date)
            let updated = base.merging(telemetry, at: date)
            guard updated.hasValues else { return }
            values[source] = updated
            if lastSaved.map({ date.timeIntervalSince($0) >= Self.saveInterval }) ?? true {
                save(at: date)
            }
            if let km = telemetry.odometerKm {
                onOdometer?(source, km)
            }
        } else if status.connection == .disconnected {
            save(at: date)
        }
    }

    func save(at date: Date = .now) {
        let stored = Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) })
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: key)
        lastSaved = date
    }

    private static func load(from defaults: UserDefaults, key: String) -> [BikeSource: LastKnownBike] {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode([String: LastKnownBike].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: stored.compactMap { key, value in BikeSource(rawValue: key).map { ($0, value) } })
    }
}
