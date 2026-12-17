import Foundation

// Plain copies of a recorded ride for the ride log exports. The app fills these from its SwiftData models;
// nothing here knows about the bike's identity, the rider or the account, so none of it can be exported.

// One recorded sample. Speeds are km/h, distances and altitude metres, angles degrees. Gear 0 is neutral.
public struct RideLogSample: Sendable, Equatable {
    public var timestamp: Date
    public var latitude: Double?
    public var longitude: Double?
    public var altitude: Double?
    public var gpsSpeed: Double?
    public var bikeSpeed: Double?
    public var course: Double?
    public var horizontalAccuracy: Double?
    public var rpm: Int?
    public var gear: Int?
    public var leanAngle: Double?
    public var longitudinalG: Double?
    public var lateralG: Double?
    public var heartRate: Int?

    public init(
        timestamp: Date,
        latitude: Double? = nil,
        longitude: Double? = nil,
        altitude: Double? = nil,
        gpsSpeed: Double? = nil,
        bikeSpeed: Double? = nil,
        course: Double? = nil,
        horizontalAccuracy: Double? = nil,
        rpm: Int? = nil,
        gear: Int? = nil,
        leanAngle: Double? = nil,
        longitudinalG: Double? = nil,
        lateralG: Double? = nil,
        heartRate: Int? = nil
    ) {
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.gpsSpeed = gpsSpeed
        self.bikeSpeed = bikeSpeed
        self.course = course
        self.horizontalAccuracy = horizontalAccuracy
        self.rpm = rpm
        self.gear = gear
        self.leanAngle = leanAngle
        self.longitudinalG = longitudinalG
        self.lateralG = lateralG
        self.heartRate = heartRate
    }

    // The bike's speed, falling back to GPS, as the app shows it.
    public var speed: Double? {
        bikeSpeed ?? gpsSpeed
    }

    var hasLocation: Bool {
        latitude != nil && longitude != nil
    }
}

// A riding mode the bike reported: the raw byte and its label, nil when the value is unknown.
public struct RideLogModeChange: Sendable, Equatable {
    public var date: Date
    public var code: Int
    public var label: String?

    public init(date: Date, code: Int, label: String?) {
        self.date = date
        self.code = code
        self.label = label
    }
}

// A ride's stored summary and its samples. `movingTime` is the ride's stored duration.
public struct RideLogRide: Sendable, Equatable {
    public var name: String
    public var kind: String
    public var startDate: Date
    public var endDate: Date
    public var distanceMetres: Double
    public var movingTime: TimeInterval
    public var averageSpeed: Double
    public var topSpeed: Double
    public var best0to60: Double?
    public var maxRPM: Int
    public var maxLean: Double?
    public var maxGForce: Double?
    public var altitudeGain: Double?
    public var maxAltitude: Double?
    public var averageHeartRate: Int?
    public var maxHeartRate: Int?
    public var phoneMounted: Bool
    public var modeChanges: [RideLogModeChange]
    public var samples: [RideLogSample]

    public init(
        name: String,
        kind: String,
        startDate: Date,
        endDate: Date,
        distanceMetres: Double = 0,
        movingTime: TimeInterval = 0,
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
        modeChanges: [RideLogModeChange] = [],
        samples: [RideLogSample] = []
    ) {
        self.name = name
        self.kind = kind
        self.startDate = startDate
        self.endDate = endDate
        self.distanceMetres = distanceMetres
        self.movingTime = movingTime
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
        self.modeChanges = modeChanges
        self.samples = samples
    }

    // Samples and mode changes oldest first. The sort is stable, so equal times keep their recorded order.
    var sortedSamples: [RideLogSample] {
        samples.enumerated()
            .sorted { $0.element.timestamp == $1.element.timestamp ? $0.offset < $1.offset : $0.element.timestamp < $1.element.timestamp }
            .map(\.element)
    }

    var sortedModeChanges: [RideLogModeChange] {
        modeChanges.enumerated()
            .sorted { $0.element.date == $1.element.date ? $0.offset < $1.offset : $0.element.date < $1.element.date }
            .map(\.element)
    }
}
