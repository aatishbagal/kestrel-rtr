#if DEBUG
import Foundation
import SwiftData
import SwiftUI

enum PreviewSeedData {
    static func makeContainer() throws -> ModelContainer {
        let container = try ModelContainer.kestrelInMemory()
        try insert(into: container.mainContext)
        return container
    }

    static func insert(into context: ModelContext, now: Date = .now) throws {
        for ride in rides(relativeTo: now) {
            context.insert(ride)
        }
        for place in pinnedPlaces {
            context.insert(place)
        }
        context.insert(Bike())
        try context.save()
        try Place.setParked(
            name: "Balaji Nagar",
            latitude: 18.4655,
            longitude: 73.8577,
            at: now.addingTimeInterval(-2 * 3600),
            in: context
        )
    }

    static var pinnedPlaces: [Place] {
        [
            Place(kind: .pinned, name: "Home", latitude: 18.5074, longitude: 73.8077, sortOrder: 0),
            Place(kind: .pinned, name: "Work", latitude: 18.5913, longitude: 73.7389, sortOrder: 1),
        ]
    }

    static func rides(relativeTo now: Date) -> [Ride] {
        [
            ride(.sortie, daysAgo: 3, hour: 8, minute: 50, kilometres: 10.3, seconds: 1979, now: now,
                 topSpeed: 74, best0to60: 9.9, maxRPM: 5000, lean: -19, gForce: 1.11,
                 heartRate: (104, 138), navigatedTo: "Balaji Nagar", withSamples: true),
            ride(.sortie, daysAgo: 11, hour: 6, minute: 15, kilometres: 42.7, seconds: 4870, now: now,
                 topSpeed: 96, best0to60: 7.8, maxRPM: 8900, lean: 31, gForce: 1.24,
                 heartRate: nil, navigatedTo: "Sinhagad Fort", withSamples: true),
            ride(.sortie, daysAgo: 36, hour: 19, minute: 31, kilometres: 5.1, seconds: 785, now: now,
                 topSpeed: 52, best0to60: nil, maxRPM: 6200, lean: nil, gForce: nil,
                 heartRate: nil, navigatedTo: nil, withSamples: false),
            ride(.auto, daysAgo: 1, hour: 19, minute: 4, kilometres: 5.1, seconds: 857, now: now,
                 topSpeed: 48, best0to60: nil, maxRPM: 5400, lean: nil, gForce: nil,
                 heartRate: (96, 121), navigatedTo: nil, withSamples: true),
            ride(.auto, daysAgo: 2, hour: 9, minute: 12, kilometres: 12.8, seconds: 1843, now: now,
                 topSpeed: 67, best0to60: 10.4, maxRPM: 7100, lean: 22, gForce: 0.94,
                 heartRate: nil, navigatedTo: nil, withSamples: false),
            ride(.auto, daysAgo: 4, hour: 18, minute: 40, kilometres: 3.4, seconds: 611, now: now,
                 topSpeed: 41, best0to60: nil, maxRPM: 4800, lean: nil, gForce: nil,
                 heartRate: nil, navigatedTo: nil, withSamples: false),
            ride(.auto, daysAgo: 9, hour: 13, minute: 5, kilometres: 21.6, seconds: 2955, now: now,
                 topSpeed: 82, best0to60: 8.6, maxRPM: 8200, lean: nil, gForce: nil,
                 heartRate: (99, 131), navigatedTo: nil, withSamples: false),
            ride(.auto, daysAgo: 33, hour: 8, minute: 22, kilometres: 7.9, seconds: 1320, now: now,
                 topSpeed: 58, best0to60: nil, maxRPM: 6000, lean: 17, gForce: 0.81,
                 heartRate: nil, navigatedTo: nil, withSamples: false),
            ride(.auto, daysAgo: 41, hour: 21, minute: 47, kilometres: 1.2, seconds: 248, now: now,
                 topSpeed: 34, best0to60: nil, maxRPM: 4100, lean: nil, gForce: nil,
                 heartRate: nil, navigatedTo: nil, withSamples: false),
            ride(.auto, daysAgo: 52, hour: 17, minute: 58, kilometres: 64.3, seconds: 6412, now: now,
                 topSpeed: 104, best0to60: 7.4, maxRPM: 9400, lean: nil, gForce: nil,
                 heartRate: nil, navigatedTo: nil, withSamples: false),
            ride(.auto, daysAgo: 68, hour: 11, minute: 30, kilometres: 18.2, seconds: 2410, now: now,
                 topSpeed: 76, best0to60: 9.1, maxRPM: 7800, lean: 26, gForce: 1.02,
                 heartRate: (101, 142), navigatedTo: nil, withSamples: false),
        ]
    }

    private static func ride(
        _ kind: Ride.Kind,
        daysAgo: Int,
        hour: Int,
        minute: Int,
        kilometres: Double,
        seconds: TimeInterval,
        now: Date,
        topSpeed: Double,
        best0to60: Double?,
        maxRPM: Int,
        lean: Double?,
        gForce: Double?,
        heartRate: (average: Int, max: Int)?,
        navigatedTo: String?,
        withSamples: Bool
    ) -> Ride {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        let start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        let stoppedTime = seconds * 0.08
        let end = start.addingTimeInterval(seconds + stoppedTime)
        let mounted = lean != nil
        return Ride(
            kind: kind,
            startDate: start,
            endDate: end,
            distance: kilometres * 1000,
            duration: seconds,
            averageSpeed: kilometres / (seconds / 3600),
            topSpeed: topSpeed,
            best0to60: best0to60,
            maxRPM: maxRPM,
            maxLean: lean,
            maxGForce: gForce,
            altitudeGain: kilometres > 10 ? kilometres * 4.2 : nil,
            maxAltitude: kilometres > 10 ? 560 + kilometres * 2 : nil,
            averageHeartRate: heartRate?.average,
            maxHeartRate: heartRate?.max,
            phoneMounted: mounted,
            navigatedTo: navigatedTo,
            samples: withSamples ? try? RideSampleCodec.compress(samples(from: start, seconds: seconds, topSpeed: topSpeed, mounted: mounted, heartRate: heartRate?.average)) : nil
        )
    }

    private static func samples(from start: Date, seconds: TimeInterval, topSpeed: Double, mounted: Bool, heartRate: Int?) -> [RideSample] {
        stride(from: 0, to: seconds, by: 5).map { offset in
            let phase = offset / seconds
            let speed = topSpeed * 0.5 * (1 - cos(phase * .pi * 12)) * 0.9
            let gear = min(5, max(1, Int(speed / 16) + 1))
            return RideSample(
                timestamp: start.addingTimeInterval(offset),
                latitude: 18.5204 + phase * 0.05,
                longitude: 73.8567 + sin(phase * .pi) * 0.03,
                gpsSpeed: speed,
                course: phase * 360,
                horizontalAccuracy: 5,
                altitude: 560 + sin(phase * .pi * 3) * 12,
                bikeSpeed: speed,
                rpm: speed < 1 ? 1400 : 2500 + Int(speed * 60) % 4000,
                gear: speed < 1 ? 0 : gear,
                leanAngle: mounted ? sin(phase * .pi * 20) * 18 : nil,
                longitudinalG: mounted ? cos(phase * .pi * 12) * 0.3 : nil,
                lateralG: mounted ? sin(phase * .pi * 20) * 0.4 : nil,
                heartRate: heartRate.map { $0 + Int(speed / 10) }
            )
        }
    }
}

struct SeededModelContainer: PreviewModifier {
    static func makeSharedContext() throws -> ModelContainer {
        try PreviewSeedData.makeContainer()
    }

    func body(content: Content, context: ModelContainer) -> some View {
        content.modelContainer(context)
    }
}

extension PreviewTrait where T == Preview.ViewTraits {
    static var seededData: Self { .modifier(SeededModelContainer()) }
}
#endif
