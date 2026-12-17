import BikeKit
import BikeProtocol
import Foundation
import SwiftData
import Testing
@testable import Kestrel

private let start = Date(timeIntervalSince1970: 1_790_000_000)
private let metresPerDegreeLatitude = 111_000.0

private final class FakeBikeService: BikeService {
    var status = BikeStatus.disconnected

    func statusUpdates() -> AsyncStream<BikeStatus> {
        AsyncStream { $0.finish() }
    }

    func start() {}
    func stop() {}
}

private final class FakeLocationProvider: LocationProvider {
    private(set) var authorizationRequests = 0
    private(set) var isUpdating = false

    func requestAuthorization() {
        authorizationRequests += 1
    }

    func setUpdating(_ isUpdating: Bool) {
        self.isUpdating = isUpdating
    }

    func locationUpdates() -> AsyncStream<LocationFix> {
        AsyncStream { $0.finish() }
    }

    func currentLocation() async -> LocationFix? {
        nil
    }
}

private final class Harness {
    let context: ModelContext
    let location = FakeLocationProvider()
    let service: RideRecordingService
    var detectsRidesAutomatically = true

    private(set) var now = start
    private var latitude = 18.52

    init() throws {
        context = ModelContext(try ModelContainer.kestrelInMemory())
        var harness: Harness?
        service = RideRecordingService(
            bikeService: FakeBikeService(),
            locationProvider: location,
            modelContext: context,
            detectsRidesAutomatically: { harness?.detectsRidesAutomatically ?? true }
        )
        harness = self
    }

    // Advances one second at a time: the bike reports its own speed, the phone moves at the GPS speed.
    func ride(
        seconds: Int,
        gpsKmh: Double?,
        bikeKmh: Int? = nil,
        connected: Bool = true,
        metresPerSecond: Double? = nil,
        accuracy: Double = 5
    ) {
        for _ in 0..<seconds {
            now = now.addingTimeInterval(1)
            if let bikeKmh, connected {
                service.apply(BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: bikeKmh, rpm: 2000 + bikeKmh * 50, gear: bikeKmh == 0 ? .neutral : .engaged(3))))
            } else {
                service.apply(connected ? BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 1400, gear: .neutral)) : .disconnected)
            }
            if let gpsKmh {
                latitude += (metresPerSecond ?? gpsKmh / 3.6) / metresPerDegreeLatitude
                service.apply(LocationFix(timestamp: now, latitude: latitude, longitude: 73.85, speedKmh: gpsKmh, course: 0, horizontalAccuracy: accuracy))
            }
            service.tick(at: now)
        }
    }

    func savedRides() throws -> [Ride] {
        try context.fetch(FetchDescriptor<Ride>(sortBy: [SortDescriptor(\.startDate)]))
    }
}

@Suite struct RideDetectorTests {
    @Test func startsAfterThirtySecondsAboveTenKmhWithTheBikeConnected() {
        var detector = RideDetector()
        for second in 0..<30 {
            #expect(detector.start(at: start.addingTimeInterval(Double(second)), isConnected: true, gpsSpeedKmh: 12) == nil)
        }
        #expect(detector.start(at: start.addingTimeInterval(30), isConnected: true, gpsSpeedKmh: 12) == start)
    }

    @Test func slowingDownRestartsTheWindow() {
        var detector = RideDetector()
        for second in 0..<20 {
            _ = detector.start(at: start.addingTimeInterval(Double(second)), isConnected: true, gpsSpeedKmh: 25)
        }
        #expect(detector.start(at: start.addingTimeInterval(20), isConnected: true, gpsSpeedKmh: 6) == nil)
        for second in 21..<51 {
            #expect(detector.start(at: start.addingTimeInterval(Double(second)), isConnected: true, gpsSpeedKmh: 25) == nil)
        }
        #expect(detector.start(at: start.addingTimeInterval(51), isConnected: true, gpsSpeedKmh: 25) == start.addingTimeInterval(21))
    }

    @Test func movementWithoutTheBikeOrWithoutGPSNeverStarts() {
        var detector = RideDetector()
        for second in 0...60 {
            #expect(detector.start(at: start.addingTimeInterval(Double(second)), isConnected: false, gpsSpeedKmh: 40) == nil)
        }
        for second in 61...121 {
            #expect(detector.start(at: start.addingTimeInterval(Double(second)), isConnected: true, gpsSpeedKmh: nil) == nil)
        }
    }

    @Test func endsTwoMinutesAfterDisconnectingAtTheMomentOfDisconnect() {
        var detector = RideDetector()
        #expect(detector.end(at: start, isConnected: true, gpsSpeedKmh: 30) == nil)
        for second in 1..<121 {
            #expect(detector.end(at: start.addingTimeInterval(Double(second)), isConnected: false, gpsSpeedKmh: 30) == nil)
        }
        let end = detector.end(at: start.addingTimeInterval(121), isConnected: false, gpsSpeedKmh: 30)
        #expect(end == RideDetector.End(date: start.addingTimeInterval(1), reason: .disconnected))
    }

    @Test func reconnectingWithinTheGracePeriodKeepsTheRide() {
        var detector = RideDetector()
        for second in 0..<100 {
            #expect(detector.end(at: start.addingTimeInterval(Double(second)), isConnected: false, gpsSpeedKmh: 30) == nil)
        }
        for second in 100..<300 {
            #expect(detector.end(at: start.addingTimeInterval(Double(second)), isConnected: second % 50 != 0, gpsSpeedKmh: 30) == nil)
        }
    }

    @Test func endsAfterStandingStillForThreeMinutesButNotAtATrafficLight() {
        var detector = RideDetector()
        for second in 0..<90 {
            #expect(detector.end(at: start.addingTimeInterval(Double(second)), isConnected: true, gpsSpeedKmh: 0) == nil)
        }
        #expect(detector.end(at: start.addingTimeInterval(90), isConnected: true, gpsSpeedKmh: 35) == nil)
        for second in 91..<271 {
            #expect(detector.end(at: start.addingTimeInterval(Double(second)), isConnected: true, gpsSpeedKmh: 1) == nil)
        }
        let end = detector.end(at: start.addingTimeInterval(271), isConnected: true, gpsSpeedKmh: 1)
        #expect(end == RideDetector.End(date: start.addingTimeInterval(91), reason: .stopped))
    }

    @Test func losingGPSDoesNotCountAsStopping() {
        var detector = RideDetector()
        _ = detector.end(at: start, isConnected: true, gpsSpeedKmh: 40)
        for second in 1...400 {
            #expect(detector.end(at: start.addingTimeInterval(Double(second)), isConnected: true, gpsSpeedKmh: nil) == nil)
        }
    }
}

@Suite struct RideRecordingServiceTests {
    @Test func detectsARideBackdatesItToTheStartOfMovementAndSavesIt() throws {
        let harness = try Harness()
        harness.ride(seconds: 10, gpsKmh: 0, bikeKmh: 0)
        #expect(harness.location.isUpdating)

        harness.ride(seconds: 30, gpsKmh: 36, bikeKmh: 36)
        #expect(harness.service.activeRide == nil)
        harness.ride(seconds: 1, gpsKmh: 36, bikeKmh: 36)
        let active = try #require(harness.service.activeRide)
        #expect(active.kind == .auto)
        #expect(active.startedAt == start.addingTimeInterval(11))
        #expect(harness.service.isRideScreenPresented)

        harness.ride(seconds: 240, gpsKmh: 72, bikeKmh: 72)
        let disconnectedAt = harness.now.addingTimeInterval(1)
        harness.ride(seconds: 130, gpsKmh: 0, connected: false)

        #expect(harness.service.activeRide == nil)
        #expect(!harness.service.isRideScreenPresented)
        let ride = try #require(try harness.savedRides().first)
        #expect(try harness.savedRides().count == 1)
        #expect(ride.kind == .auto)
        #expect(ride.name.hasPrefix("Ride · "))
        #expect(ride.startDate == start.addingTimeInterval(11))
        #expect(ride.endDate == disconnectedAt)
        #expect(abs(ride.distance - (31 * 10 + 240 * 20)) < 150)
        #expect(ride.topSpeed == 72)
        #expect(ride.maxRPM == 2000 + 72 * 50)
        #expect(ride.best0to60 == nil)
        #expect(ride.maxLean == nil && ride.maxGForce == nil && ride.maxAltitude == nil && ride.averageHeartRate == nil)
        #expect(harness.service.lastSavedRideID == ride.id)

        let samples = try RideSampleCodec.decompress(try #require(ride.samples))
        #expect(samples.first?.timestamp == ride.startDate)
        #expect(samples.allSatisfy { $0.timestamp <= disconnectedAt })
        #expect(samples.contains { $0.bikeSpeed == 72 && $0.rpm != nil && $0.gear == 3 && $0.latitude != nil && $0.course == 0 })
    }

    @Test func disablingDetectionStopsAutoRidesAndLocation() throws {
        let harness = try Harness()
        harness.detectsRidesAutomatically = false
        harness.ride(seconds: 120, gpsKmh: 50, bikeKmh: 50)
        #expect(harness.service.activeRide == nil)
        #expect(!harness.location.isUpdating)
        #expect(try harness.savedRides().isEmpty)
    }

    @Test func locationRunsOnlyWhileItCanBeUsed() throws {
        let harness = try Harness()
        harness.ride(seconds: 5, gpsKmh: nil, connected: false)
        #expect(!harness.location.isUpdating)
        harness.ride(seconds: 5, gpsKmh: 0, bikeKmh: 0)
        #expect(harness.location.isUpdating)
        #expect(harness.location.authorizationRequests > 0)
        harness.ride(seconds: 5, gpsKmh: nil, connected: false)
        #expect(!harness.location.isUpdating)
    }

    @Test func aSortieRecordsUntilTheRiderEndsIt() throws {
        let harness = try Harness()
        harness.detectsRidesAutomatically = false
        harness.service.startSortie(at: harness.now)
        #expect(harness.service.activeRide?.kind == .sortie)
        #expect(harness.location.isUpdating)

        harness.ride(seconds: 1, gpsKmh: 0, bikeKmh: 0)
        for speed in stride(from: 10, through: 80, by: 10) {
            harness.ride(seconds: 1, gpsKmh: Double(speed), bikeKmh: speed)
        }
        harness.ride(seconds: 60, gpsKmh: 80, bikeKmh: 80)
        harness.ride(seconds: 600, gpsKmh: 0, connected: false)
        #expect(harness.service.activeRide?.kind == .sortie)

        harness.service.endRide(saving: true, at: harness.now)
        #expect(harness.service.activeRide == nil)
        let ride = try #require(try harness.savedRides().first)
        #expect(ride.kind == .sortie)
        #expect(ride.name.hasPrefix("Sortie · "))
        #expect(ride.startDate == start)
        #expect(ride.endDate == harness.now)
        #expect(ride.topSpeed == 80)
        #expect(ride.best0to60 == 6)
        #expect(ride.distance > 1300)
    }

    @Test func discardingAnEndedRideSavesNothing() throws {
        let harness = try Harness()
        harness.service.startSortie(at: harness.now)
        harness.ride(seconds: 20, gpsKmh: 30, bikeKmh: 30)
        harness.service.endRide(saving: false, at: harness.now)
        #expect(harness.service.activeRide == nil)
        #expect(try harness.savedRides().isEmpty)
        #expect(harness.service.lastSavedRideID == nil)
    }

    @Test func aDiscardedRideCanBeRestoredForAFewSeconds() throws {
        let harness = try Harness()
        harness.service.startSortie(at: harness.now)
        harness.ride(seconds: 20, gpsKmh: 30, bikeKmh: 30)
        harness.service.endRide(saving: false, at: harness.now)
        let discarded = try #require(harness.service.discardedRide)

        harness.ride(seconds: Int(RideRecordingService.undoDiscardWindow) - 1, gpsKmh: 0, connected: false)
        harness.service.undoDiscard()

        #expect(harness.service.discardedRide == nil)
        let saved = try #require(try harness.savedRides().first)
        #expect(saved.id == discarded.ride.id)
        #expect(saved.kind == .sortie)
        #expect(harness.service.lastSavedRideID == saved.id)
    }

    @Test func aDiscardIsFinalOnceTheUndoWindowEnds() throws {
        let harness = try Harness()
        harness.service.startSortie(at: harness.now)
        harness.ride(seconds: 20, gpsKmh: 30, bikeKmh: 30)
        harness.service.endRide(saving: false, at: harness.now)

        harness.ride(seconds: Int(RideRecordingService.undoDiscardWindow), gpsKmh: 0, connected: false)
        #expect(harness.service.discardedRide == nil)
        harness.service.undoDiscard()
        #expect(try harness.savedRides().isEmpty)
    }

    @Test func endingAnAutoRideByHandWaitsForTheNextConnection() throws {
        let harness = try Harness()
        harness.ride(seconds: 40, gpsKmh: 40, bikeKmh: 40)
        #expect(harness.service.activeRide?.kind == .auto)
        harness.service.endRide(saving: true, at: harness.now)

        harness.ride(seconds: 120, gpsKmh: 40, bikeKmh: 40)
        #expect(harness.service.activeRide == nil)

        harness.ride(seconds: 3, gpsKmh: 40, connected: false)
        harness.ride(seconds: 40, gpsKmh: 40, bikeKmh: 40)
        #expect(harness.service.activeRide?.kind == .auto)
        #expect(try harness.savedRides().count == 1)
    }

    @Test func endsAfterStandingStillEvenWhenTheGPSStopsSendingFixes() throws {
        let harness = try Harness()
        harness.ride(seconds: 60, gpsKmh: 40, bikeKmh: 40)
        harness.ride(seconds: 1, gpsKmh: 0, bikeKmh: 0)
        let stoppedAt = harness.now
        harness.ride(seconds: 179, gpsKmh: nil, bikeKmh: 0)
        #expect(harness.service.activeRide?.kind == .auto)
        harness.ride(seconds: 1, gpsKmh: nil, bikeKmh: 0)

        #expect(harness.service.activeRide == nil)
        let ride = try #require(try harness.savedRides().first)
        #expect(ride.endDate == stoppedAt)
    }

    @Test func aShortAutoRideIsHeldUntilTheRiderDecides() throws {
        let harness = try Harness()
        harness.ride(seconds: 40, gpsKmh: 12, bikeKmh: 12, metresPerSecond: 1)
        #expect(harness.service.activeRide != nil)
        harness.ride(seconds: 125, gpsKmh: 0, connected: false)

        #expect(harness.service.activeRide == nil)
        let pending = try #require(harness.service.pendingShortRide)
        #expect(pending.reason == .disconnected)
        #expect(pending.ride.distance < RideRecordingService.shortRideMetres)
        #expect(try harness.savedRides().isEmpty)

        harness.service.resolvePendingShortRide(saving: true)
        #expect(harness.service.pendingShortRide == nil)
        #expect(try harness.savedRides().count == 1)
    }

    @Test func reportsRideStartsAndEndsForTheLiveActivity() throws {
        let harness = try Harness()
        var events: [String] = []
        harness.service.onRideEvent = { event in
            switch event {
            case .started(let ride): events.append("started \(ride.kind.rawValue)")
            case .ended(let ride, let outcome): events.append("ended \(ride.kind.rawValue) \(outcome)")
            }
        }
        harness.service.startSortie(at: harness.now)
        harness.service.startSortie(at: harness.now)
        harness.ride(seconds: 20, gpsKmh: 30, bikeKmh: 30)
        harness.service.endRide(saving: true, at: harness.now)
        harness.service.startSortie(at: harness.now)
        harness.service.endRide(saving: false, at: harness.now)
        harness.ride(seconds: 40, gpsKmh: 12, bikeKmh: 12, metresPerSecond: 1)
        harness.ride(seconds: 125, gpsKmh: 0, connected: false)

        #expect(events == ["started sortie", "ended sortie saved", "started sortie", "ended sortie discarded", "started auto", "ended auto awaitingDecision"])
    }

    @Test func tracksTheTopSpeedSoFar() throws {
        let harness = try Harness()
        harness.service.startSortie(at: harness.now)
        #expect(harness.service.activeRide?.topSpeed == nil)
        harness.ride(seconds: 5, gpsKmh: 40, bikeKmh: 40)
        harness.ride(seconds: 5, gpsKmh: 70, bikeKmh: 72)
        harness.ride(seconds: 5, gpsKmh: 20, bikeKmh: 20)
        #expect(harness.service.activeRide?.topSpeed == 72)
    }

    @Test func aDiscardedShortRideCanBeRestored() throws {
        let harness = try Harness()
        harness.ride(seconds: 40, gpsKmh: 12, bikeKmh: 12, metresPerSecond: 1)
        harness.ride(seconds: 125, gpsKmh: 0, connected: false)
        let pending = try #require(harness.service.pendingShortRide)

        harness.service.resolvePendingShortRide(saving: false, at: harness.now)
        #expect(harness.service.pendingShortRide == nil)
        #expect(harness.service.discardedRide?.ride.id == pending.ride.id)
        #expect(try harness.savedRides().isEmpty)

        harness.service.undoDiscard()
        #expect(try harness.savedRides().map(\.id) == [pending.ride.id])
    }
}

@Suite struct RideStatisticsTests {
    private func samples(_ speeds: [Double?], bike: Bool = true) -> [RideSample] {
        speeds.enumerated().map { second, speed in
            RideSample(timestamp: start.addingTimeInterval(Double(second)), gpsSpeed: speed, bikeSpeed: bike ? speed : nil, rpm: speed.map { 1400 + Int($0) * 60 })
        }
    }

    @Test func bestZeroToSixtyIsTheQuickestLaunchInterpolatedBetweenSamples() {
        let slow = [0.0, 10, 20, 30, 40, 50, 55, 58, 62, 70, 40, 20, 0]
        let quick = [0.0, 15, 30, 45, 55, 65, 70]
        let statistics = RideStatistics(samples: samples(slow + quick))
        #expect(statistics.best0to60.map { abs($0 - 4.5) < 0.001 } == true)
    }

    @Test func bestZeroToSixtyIsNilWithoutALaunchFromStandstill() {
        #expect(RideStatistics(samples: samples([20, 40, 60, 80])).best0to60 == nil)
        #expect(RideStatistics(samples: samples([0, 20, 40, 55, 30, 0])).best0to60 == nil)
        #expect(RideStatistics(samples: samples([0, 30, 60], bike: false)).best0to60 == nil)
    }

    @Test func movingTimeAverageTopAndRPMIgnoreStops() {
        let statistics = RideStatistics(samples: samples([0, 0, 20, 40, 60, 0, 0, 0]))
        #expect(statistics.movingTime == 3)
        #expect(statistics.averageSpeed == 40)
        #expect(statistics.topSpeed == 60)
        #expect(statistics.maxRPM == 1400 + 60 * 60)
    }

    @Test func emptyRideHasNoStatistics() {
        let statistics = RideStatistics(samples: [])
        #expect(statistics.movingTime == 0 && statistics.topSpeed == 0 && statistics.best0to60 == nil && statistics.maxRPM == 0)
    }
}

@Suite struct RideTrackTests {
    private func sample(_ second: Double, latitudeMetres: Double, speed: Double? = 36, accuracy: Double? = 5) -> RideSample {
        RideSample(
            timestamp: start.addingTimeInterval(second),
            latitude: 18.52 + latitudeMetres / metresPerDegreeLatitude,
            longitude: 73.85,
            gpsSpeed: speed,
            horizontalAccuracy: accuracy
        )
    }

    @Test func accumulatesDistanceBetweenAccurateMovingFixes() {
        let track = RideTrack(samples: (0...10).map { sample(Double($0), latitudeMetres: Double($0) * 10) })
        #expect(abs(track.distance - 100) < 2)
    }

    @Test func skipsInaccurateFixesStandingJitterAndGaps() {
        let track = RideTrack(samples: [
            sample(0, latitudeMetres: 0),
            sample(1, latitudeMetres: 8, speed: 0.2),
            sample(2, latitudeMetres: 0, speed: 0.2),
            sample(3, latitudeMetres: 900, accuracy: 120),
            RideSample(timestamp: start.addingTimeInterval(4), bikeSpeed: 30),
            sample(5, latitudeMetres: 50),
        ])
        #expect(abs(track.distance - 50) < 2)
        #expect(track.samples.count == 6)
    }

    @Test func trimmingDropsLaterSamplesAndTheirDistance() {
        let track = RideTrack(samples: (0...10).map { sample(Double($0), latitudeMetres: Double($0) * 10) })
        let trimmed = track.trimmed(through: start.addingTimeInterval(4))
        #expect(trimmed.samples.count == 5)
        #expect(abs(trimmed.distance - 40) < 1)
    }
}

@Suite struct LifetimeStatsTests {
    @Test func totalsEveryRide() {
        let rides = [
            Ride(kind: .auto, startDate: start, endDate: start.addingTimeInterval(900), distance: 5_100, duration: 857, topSpeed: 48),
            Ride(kind: .sortie, startDate: start, endDate: start.addingTimeInterval(2_100), distance: 10_300, duration: 1_979, topSpeed: 74.4),
            Ride(kind: .auto, startDate: start, endDate: start.addingTimeInterval(700), distance: 3_400, duration: 611, topSpeed: 41),
        ]
        let stats = LifetimeStats(rides: rides)
        #expect(stats.rideCount == 3)
        #expect(stats.distance == 18_800)
        #expect(stats.topSpeed == 74.4)
        #expect(stats.timeRidden == 3_447)
    }

    @Test func noRidesHaveNoTopSpeed() {
        let stats = LifetimeStats(rides: [])
        #expect(stats.rideCount == 0)
        #expect(stats.distance == 0)
        #expect(stats.topSpeed == nil)
        #expect(stats.timeRidden == 0)
    }

    @Test func matchesTheSeededRides() {
        let rides = PreviewSeedData.rides(relativeTo: start)
        let stats = LifetimeStats(rides: rides)
        #expect(stats.rideCount == rides.count)
        #expect(stats.topSpeed == rides.map(\.topSpeed).max())
        #expect(stats.distance == rides.reduce(0) { $0 + $1.distance })
    }
}

// Riding modes from heartbeat 56 are stored with their times in the ride record (0.18.0).
@MainActor
@Suite struct RideModeRecordingTests {
    private func status(_ mode: RidingMode?, changedAt: Date?) -> BikeStatus {
        BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 20, rpm: 3000, gear: .engaged(2), ridingMode: mode, ridingModeChangedAt: changedAt))
    }

    @Test func theStartModeAndEachChangeAreSavedWithTheirTimes() throws {
        let harness = try Harness()
        let service = harness.service
        service.apply(status(.sport, changedAt: start.addingTimeInterval(-300)), at: start)
        service.startSortie(at: start)
        service.apply(status(.sport, changedAt: start.addingTimeInterval(-300)), at: start.addingTimeInterval(5))
        service.apply(status(.rain, changedAt: start.addingTimeInterval(10)), at: start.addingTimeInterval(10))
        service.apply(.disconnected, at: start.addingTimeInterval(20))
        service.apply(status(.rain, changedAt: start.addingTimeInterval(30)), at: start.addingTimeInterval(30))
        service.apply(status(.unknown(0x09), changedAt: start.addingTimeInterval(40)), at: start.addingTimeInterval(40))
        service.apply(status(.urban, changedAt: start.addingTimeInterval(50)), at: start.addingTimeInterval(50))
        service.endRide(saving: true, at: start.addingTimeInterval(60))
        let ride = try #require(try harness.savedRides().first)
        let changes = ride.modeChanges
        #expect(changes.map(\.raw) == [0x02, 0x03, 0x09, 0x01])
        #expect(changes.map(\.label) == ["Sport", "Rain", nil, "Urban"])
        #expect(changes.map(\.date) == [0, 10, 40, 50].map { start.addingTimeInterval($0) })
    }

    @Test func aRideWithoutHeartbeatsStoresNothing() throws {
        let harness = try Harness()
        harness.service.apply(status(nil, changedAt: nil), at: start)
        harness.service.startSortie(at: start)
        harness.service.endRide(saving: true, at: start.addingTimeInterval(60))
        let ride = try #require(try harness.savedRides().first)
        #expect(ride.ridingModeChanges == nil)
        #expect(ride.modeChanges.isEmpty)
    }

    @Test func storedChangesSurviveEncoding() throws {
        let changes = [RideModeChange(date: start, mode: .sport), RideModeChange(date: start.addingTimeInterval(3), mode: .rain)]
        #expect(RideModeChange.decode(RideModeChange.encode(changes)) == changes)
        #expect(RideModeChange.encode([]) == nil)
        #expect(RideModeChange.decode(nil).isEmpty)
    }
}
