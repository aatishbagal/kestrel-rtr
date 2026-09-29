import Foundation

// Placeholder until ride recording lands later in milestone 6. The fields mirror
// SCREENS_AND_DATA.md's sample stream, but the JSON + LZFSE encoding below is a stand-in,
// not the final on-disk format. Do not rely on it for real rides.
struct RideSample: Codable, Equatable {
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

enum RideSampleCodec {
    static func compress(_ samples: [RideSample]) throws -> Data {
        let encoded = try JSONEncoder().encode(samples)
        return try (encoded as NSData).compressed(using: .lzfse) as Data
    }

    static func decompress(_ data: Data) throws -> [RideSample] {
        let decoded = try (data as NSData).decompressed(using: .lzfse) as Data
        return try JSONDecoder().decode([RideSample].self, from: decoded)
    }
}
