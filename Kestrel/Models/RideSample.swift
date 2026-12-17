import Foundation

nonisolated struct RideSample: Codable, Equatable, Sendable {
    var timestamp: Date
    var latitude: Double?
    var longitude: Double?
    var gpsSpeed: Double?
    var course: Double?
    var horizontalAccuracy: Double?
    var altitude: Double?
    var bikeSpeed: Double?
    var rpm: Int?
    var gear: Int?
    var leanAngle: Double?
    var longitudinalG: Double?
    var lateralG: Double?
    var heartRate: Int?
}

nonisolated extension RideSample {
    // The bike's speed, falling back to GPS for samples recorded while it was disconnected.
    var speed: Double? {
        bikeSpeed ?? gpsSpeed
    }
}
