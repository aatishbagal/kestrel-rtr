import Foundation
import SwiftData

@Model
final class Ride {
    enum Kind: String, Codable, CaseIterable {
        case auto
        case sortie
    }

    var id: UUID = UUID()
    var rawKind: String = Kind.auto.rawValue
    var name: String = ""
    var startDate: Date = Date.now
    var endDate: Date = Date.now
    var distance: Double = 0
    var duration: TimeInterval = 0
    var averageSpeed: Double = 0
    var topSpeed: Double = 0
    var best0to60: Double?
    var maxRPM: Int = 0
    var maxLean: Double?
    var maxGForce: Double?
    var altitudeGain: Double?
    var maxAltitude: Double?
    var averageHeartRate: Int?
    var maxHeartRate: Int?
    var phoneMounted: Bool = false
    var navigatedTo: String?
    var routeThumbnail: Data?
    @Attribute(.externalStorage) var samples: Data?
    // Added in 0.18.0: the riding modes the bike reported, as JSON [RideModeChange]. Optional, so older
    // rides and older stores migrate without a value.
    var ridingModeChanges: Data?
    // The bike this belongs to. Nil means the first bike.
    var bikeID: UUID?

    init(
        id: UUID = UUID(),
        kind: Kind,
        name: String? = nil,
        startDate: Date,
        endDate: Date,
        distance: Double = 0,
        duration: TimeInterval = 0,
        averageSpeed: Double = 0,
        topSpeed: Double = 0,
        best0to60: Double? = nil,
        maxRPM: Int = 0,
        maxLean: Double? = nil,
        maxGForce: Double? = nil,
        altitudeGain: Double? = nil,
        maxAltitude: Double? = nil,
        averageHeartRate: Int? = nil,
        maxHeartRate: Int? = nil,
        phoneMounted: Bool = false,
        navigatedTo: String? = nil,
        routeThumbnail: Data? = nil,
        samples: Data? = nil,
        ridingModeChanges: Data? = nil,
        bikeID: UUID? = nil
    ) {
        self.id = id
        self.rawKind = kind.rawValue
        self.name = name ?? Ride.defaultName(for: kind, startingAt: startDate)
        self.startDate = startDate
        self.endDate = endDate
        self.distance = distance
        self.duration = duration
        self.averageSpeed = averageSpeed
        self.topSpeed = topSpeed
        self.best0to60 = best0to60
        self.maxRPM = maxRPM
        self.maxLean = maxLean
        self.maxGForce = maxGForce
        self.altitudeGain = altitudeGain
        self.maxAltitude = maxAltitude
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.phoneMounted = phoneMounted
        self.navigatedTo = navigatedTo
        self.routeThumbnail = routeThumbnail
        self.samples = samples
        self.ridingModeChanges = ridingModeChanges
        self.bikeID = bikeID
    }

    var modeChanges: [RideModeChange] {
        RideModeChange.decode(ridingModeChanges)
    }

    var kind: Kind {
        get { Kind(rawValue: rawKind) ?? .auto }
        set { rawKind = newValue.rawValue }
    }

    var elapsedTime: TimeInterval {
        endDate.timeIntervalSince(startDate)
    }

    static func defaultName(for kind: Kind, startingAt date: Date) -> String {
        let prefix = kind == .sortie ? "Sortie" : "Ride"
        return "\(prefix) · \(date.formatted(date: .omitted, time: .shortened))"
    }
}
