import CoreLocation
import Foundation

struct RideTrack {
    static let maxHorizontalAccuracy = 50.0
    static let movingSpeedKmh = 1.0

    private(set) var samples: [RideSample] = []
    private(set) var distance: Double = 0

    private var lastPosition: CLLocation?

    init(samples: [RideSample] = []) {
        for sample in samples {
            append(sample)
        }
    }

    mutating func append(_ sample: RideSample) {
        samples.append(sample)
        guard let latitude = sample.latitude, let longitude = sample.longitude,
              let accuracy = sample.horizontalAccuracy, accuracy >= 0, accuracy <= Self.maxHorizontalAccuracy
        else { return }

        let position = CLLocation(latitude: latitude, longitude: longitude)
        // Skips GPS jitter while standing still so parked minutes don't add distance.
        if let lastPosition, (sample.gpsSpeed ?? .infinity) >= Self.movingSpeedKmh {
            distance += position.distance(from: lastPosition)
        }
        lastPosition = position
    }

    func samples(from start: Date) -> [RideSample] {
        samples.filter { $0.timestamp >= start }
    }

    func trimmed(through end: Date) -> RideTrack {
        RideTrack(samples: samples.filter { $0.timestamp <= end })
    }
}

struct RideStatistics: Equatable {
    static let launchTargetKmh = 60.0
    static let maxSampleGap: TimeInterval = 5

    var movingTime: TimeInterval = 0
    var averageSpeed: Double = 0
    var topSpeed: Double = 0
    var best0to60: Double?
    var maxRPM: Int = 0

    // Speeds come from the bike, falling back to GPS for samples recorded while it was disconnected.
    init(samples: [RideSample]) {
        var speedTime = 0.0
        for (sample, next) in zip(samples, samples.dropFirst()) {
            guard let speed = sample.speed, speed >= RideTrack.movingSpeedKmh else { continue }
            let interval = min(next.timestamp.timeIntervalSince(sample.timestamp), Self.maxSampleGap)
            movingTime += interval
            speedTime += speed * interval
        }
        averageSpeed = movingTime > 0 ? speedTime / movingTime : 0
        topSpeed = samples.compactMap(\.speed).max() ?? 0
        maxRPM = samples.compactMap(\.rpm).max() ?? 0
        best0to60 = Self.best0to60(in: samples)
    }

    // The quickest run from a standstill to 60 km/h on the bike's speed, with the crossing interpolated between samples.
    private static func best0to60(in samples: [RideSample]) -> Double? {
        var best: Double?
        var launch: Date?
        var previous: (date: Date, speed: Double)?

        for sample in samples {
            guard let speed = sample.bikeSpeed else {
                launch = nil
                previous = nil
                continue
            }
            if speed < RideTrack.movingSpeedKmh {
                launch = sample.timestamp
            } else if let start = launch, let previous, previous.speed < launchTargetKmh, speed >= launchTargetKmh {
                let fraction = (launchTargetKmh - previous.speed) / (speed - previous.speed)
                let crossing = previous.date.addingTimeInterval(fraction * sample.timestamp.timeIntervalSince(previous.date))
                let time = crossing.timeIntervalSince(start)
                best = min(best ?? time, time)
                launch = nil
            }
            previous = (sample.timestamp, speed)
        }
        return best
    }
}

private extension RideSample {
    var speed: Double? {
        bikeSpeed ?? gpsSpeed
    }
}
