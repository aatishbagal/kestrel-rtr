import BikeProtocol
import Foundation
import FuelKit
import NavKit
import SwiftData

// Everything in demo mode's store. All of it is invented, and made again each time demo mode starts.
enum DemoData {
    static let bikeName = "Demo bike"
    static let note = "Demo data"
    static let odometerKm = 6_240.0
    static let fuelLitres = 8.5
    static let insurer = "Sample insurer"
    static let testCentre = "Sample test centre"

    struct RidePlan {
        let daysAgo: Int
        let hour: Int
        let minute: Int
        let kind: Ride.Kind
        var name: String?
        let kilometres: Double
        let cruiseKmh: Double
        // Where on the demo loop the ride starts, in kilometres.
        let startsAtKm: Double
    }

    static let ridePlans = [
        RidePlan(daysAgo: 1, hour: 18, minute: 40, kind: .auto, kilometres: 9.4, cruiseKmh: 52, startsAtKm: 0),
        RidePlan(daysAgo: 2, hour: 8, minute: 55, kind: .auto, kilometres: 9.1, cruiseKmh: 48, startsAtKm: 9),
        RidePlan(daysAgo: 4, hour: 7, minute: 10, kind: .sortie, name: "Sample loop", kilometres: 25.2, cruiseKmh: 74, startsAtKm: 0),
        RidePlan(daysAgo: 6, hour: 19, minute: 5, kind: .auto, kilometres: 6.8, cruiseKmh: 46, startsAtKm: 14),
        RidePlan(daysAgo: 8, hour: 9, minute: 20, kind: .auto, kilometres: 11.6, cruiseKmh: 55, startsAtKm: 3),
        RidePlan(daysAgo: 11, hour: 6, minute: 45, kind: .sortie, name: "Morning test ride", kilometres: 31.5, cruiseKmh: 82, startsAtKm: 5),
        RidePlan(daysAgo: 14, hour: 17, minute: 30, kind: .auto, kilometres: 4.3, cruiseKmh: 42, startsAtKm: 18),
        RidePlan(daysAgo: 17, hour: 18, minute: 15, kind: .auto, kilometres: 12.9, cruiseKmh: 58, startsAtKm: 8),
        RidePlan(daysAgo: 20, hour: 10, minute: 0, kind: .auto, kilometres: 7.7, cruiseKmh: 50, startsAtKm: 21),
        RidePlan(daysAgo: 24, hour: 7, minute: 35, kind: .sortie, kilometres: 18.4, cruiseKmh: 68, startsAtKm: 12),
    ]

    static func makeContainer(now: Date = .now, calendar: Calendar = .current) throws -> ModelContainer {
        let container = try ModelContainer.kestrelInMemory()
        try seed(container.mainContext, now: now, calendar: calendar)
        return container
    }

    static func seed(_ context: ModelContext, now: Date, calendar: Calendar) throws {
        let bike = Bike(displayName: bikeName)
        context.insert(bike)
        for plan in ridePlans {
            context.insert(try DemoRide.make(plan, bikeID: bike.id, now: now, calendar: calendar))
        }
        for fill in DemoFuelData.fills(endingBefore: odometerKm, now: now) {
            fill.bikeID = bike.id
            context.insert(fill)
        }
        context.insert(ServiceRecord(
            date: day(-38, from: now, calendar: calendar),
            odometerKm: 4_900,
            totalCost: 800,
            serviceNames: ["Engine oil", "Chain lubrication"],
            notes: note,
            bikeID: bike.id
        ))
        context.insert(ServiceIntervalSetting(serviceName: "Engine oil", everyKm: 3_000, everyMonths: 6, bikeID: bike.id))
        // Reminders are off: demo mode schedules no notifications.
        context.insert(BikeDocument(
            bikeID: bike.id,
            kind: .puc,
            expiryDate: day(24, from: now, calendar: calendar),
            issueDate: day(-156, from: now, calendar: calendar),
            provider: testCentre,
            cost: 100,
            notes: note,
            remindersEnabled: false,
            createdAt: day(-156, from: now, calendar: calendar)
        ))
        context.insert(BikeDocument(
            bikeID: bike.id,
            kind: .insurance,
            expiryDate: day(210, from: now, calendar: calendar),
            issueDate: day(-155, from: now, calendar: calendar),
            provider: insurer,
            cost: 2_000,
            notes: note,
            remindersEnabled: false,
            createdAt: day(-155, from: now, calendar: calendar)
        ))
        let start = DemoRoute.start
        context.insert(Place(
            kind: .parked,
            name: "Sample parking",
            latitude: start.latitude,
            longitude: start.longitude,
            createdAt: now.addingTimeInterval(-7_500),
            bikeID: bike.id
        ))
        for (index, place) in [DemoPlaces.home, DemoPlaces.cafe].enumerated() {
            let coordinate = DemoPlaces.coordinate(of: place)
            context.insert(Place(
                kind: .pinned,
                name: place.name,
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                createdAt: now,
                sortOrder: index,
                bikeID: bike.id
            ))
        }
        try context.save()
    }

    // Noon, as documents are stored.
    private static func day(_ offset: Int, from now: Date, calendar: Calendar) -> Date {
        let day = calendar.date(byAdding: .day, value: offset, to: now) ?? now
        return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }
}

// One sample ride: a simple speed profile with stops, ridden along the demo loop. Its figures come from its own
// samples, worked out as they are for a recorded ride.
enum DemoRide {
    private static let step: TimeInterval = 2
    private static let accelerationKmhPerStep = 14.0
    private static let brakingKmhPerStep = 20.0
    private static let metresBetweenStops = 2_600.0
    private static let stopSteps = 6
    private static let waveMetres = 420.0
    private static let waveKmh = 9.0
    // Where each gear ends, and km/h per 1000 rpm in it.
    private static let gears: [(upTo: Double, ratio: Double)] = [(15, 4.5), (28, 6.8), (45, 9.4), (62, 11.2), (.infinity, 13.4)]
    private static let idleRPM = 1_400

    static func make(_ plan: DemoData.RidePlan, bikeID: UUID?, now: Date, calendar: Calendar) throws -> Ride {
        let day = calendar.date(byAdding: .day, value: -plan.daysAgo, to: now) ?? now
        let start = calendar.date(bySettingHour: plan.hour, minute: plan.minute, second: 0, of: day) ?? day
        let track = RideTrack(samples: samples(for: plan, from: start))
        let statistics = RideStatistics(samples: track.samples)
        let mode: RidingMode = plan.kind == .sortie ? .sport : .urban
        return Ride(
            kind: plan.kind,
            name: plan.name,
            startDate: start,
            endDate: track.samples.last?.timestamp ?? start,
            distance: track.distance,
            duration: statistics.movingTime,
            averageSpeed: statistics.averageSpeed,
            topSpeed: statistics.topSpeed,
            best0to60: statistics.best0to60,
            maxRPM: statistics.maxRPM,
            samples: try RideSampleCodec.compress(track.samples),
            ridingModeChanges: RideModeChange.encode([RideModeChange(date: start, mode: mode)]),
            bikeID: bikeID
        )
    }

    private static func samples(for plan: DemoData.RidePlan, from start: Date) -> [RideSample] {
        let length = plan.kilometres * 1_000
        var samples: [RideSample] = []
        var date = start
        var distance = 0.0
        var speed = 0.0
        var nextStop = metresBetweenStops

        func record() {
            let position = DemoRoute.position(atDistance: plan.startsAtKm * 1_000 + distance)
            let drive = drivetrain(at: speed)
            samples.append(RideSample(
                timestamp: date,
                latitude: position.coordinate.latitude,
                longitude: position.coordinate.longitude,
                gpsSpeed: speed,
                course: position.course,
                horizontalAccuracy: 5,
                bikeSpeed: speed.rounded(),
                rpm: drive.rpm,
                gear: drive.gear
            ))
            date += step
        }

        record()
        while distance < length {
            let target = plan.cruiseKmh + waveKmh * sin(distance / waveMetres)
            let toStop = min(nextStop, length) - distance
            if toStop <= brakingMetres(from: speed) {
                speed = max(speed - brakingKmhPerStep, 8)
            } else {
                speed = min(speed + accelerationKmhPerStep, target)
            }
            distance += speed / 3.6 * step
            record()
            if distance >= nextStop || distance >= length {
                speed = 0
                nextStop += metresBetweenStops
                for _ in 0..<stopSteps {
                    record()
                }
            }
        }
        return samples
    }

    private static func brakingMetres(from speed: Double) -> Double {
        speed * speed / (2 * brakingKmhPerStep) / 3.6 * step
    }

    private static func drivetrain(at speed: Double) -> (gear: Int, rpm: Int) {
        guard speed >= 1 else { return (0, idleRPM) }
        let index = gears.firstIndex { speed < $0.upTo } ?? gears.count - 1
        return (index + 1, max(Int(speed / gears[index].ratio * 1_000), idleRPM))
    }
}
