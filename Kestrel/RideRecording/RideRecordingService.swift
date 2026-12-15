import BikeKit
import BikeProtocol
import Foundation
import Observation
import OSLog
import SwiftData

@MainActor
@Observable
final class RideRecordingService {
    struct ActiveRide {
        let id = UUID()
        var kind: Ride.Kind
        let startedAt: Date
        var distanceMetres: Double
        var topSpeed: Double?
    }

    enum RideEvent {
        enum Outcome {
            case saved
            case discarded
            case awaitingDecision
        }

        case started(ActiveRide)
        case ended(Ride, Outcome)
    }

    struct PendingShortRide {
        let ride: Ride
        let reason: RideDetector.EndReason
    }

    struct DiscardedRide {
        let ride: Ride
        let expiresAt: Date
    }

    static let shortRideMetres = 100.0
    static let sampleInterval = Duration.seconds(1)
    static let maxFixAge: TimeInterval = 5
    static let preRollDuration: TimeInterval = 60
    static let undoDiscardWindow: TimeInterval = 8

    private(set) var status: BikeStatus
    private(set) var activeRide: ActiveRide?
    // An auto-detected ride under 100 m, or one ended from a widget, held in memory until the rider decides to save or discard it.
    private(set) var pendingShortRide: PendingShortRide?
    // A discarded ride, kept in memory for a few seconds so the rider can undo the discard.
    private(set) var discardedRide: DiscardedRide?
    private(set) var lastSavedRideID: UUID?
    var isRideScreenPresented = false
    @ObservationIgnored var onRideEvent: ((RideEvent) -> Void)?
    // What became of a finished ride: saved once it is in the store (also when a short ride is kept or a discard
    // is undone), awaiting a decision, or discarded.
    @ObservationIgnored var onRideOutcome: ((Ride, RideEvent.Outcome) -> Void)?

    @ObservationIgnored private let bikeService: any BikeService
    @ObservationIgnored private let locationProvider: any LocationProvider
    @ObservationIgnored private let modelContext: ModelContext
    @ObservationIgnored private let detectsRidesAutomatically: () -> Bool
    @ObservationIgnored private var detector = RideDetector()
    @ObservationIgnored private var track = RideTrack()
    @ObservationIgnored private var preRoll = RideTrack()
    @ObservationIgnored private var lastFix: LocationFix?
    @ObservationIgnored private var autoRideEndedForConnection = false
    @ObservationIgnored private var modeChanges: [RideModeChange] = []
    @ObservationIgnored private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "RideRecording")

    init(
        bikeService: any BikeService,
        locationProvider: any LocationProvider,
        modelContext: ModelContext,
        detectsRidesAutomatically: @escaping () -> Bool = {
            UserDefaults.standard.object(forKey: SettingsKeys.detectsRidesAutomatically) as? Bool ?? true
        }
    ) {
        self.bikeService = bikeService
        self.locationProvider = locationProvider
        self.modelContext = modelContext
        self.detectsRidesAutomatically = detectsRidesAutomatically
        status = bikeService.status
    }

    var isActiveRideShort: Bool {
        (activeRide?.distanceMetres ?? 0) < Self.shortRideMetres
    }

    func run() async {
        if detectsRidesAutomatically() {
            locationProvider.requestAuthorization()
        }
        async let bike: Void = observeBike()
        async let location: Void = observeLocation()
        async let clock: Void = runClock()
        _ = await (bike, location, clock)
    }

    func startSortie(at date: Date = .now) {
        guard activeRide == nil else { return }
        begin(.sortie, at: date, track: RideTrack(samples: [sample(at: date)]))
    }

    // From a widget, a control or Siri. An auto-detected ride that is recording becomes the sortie: the same ride and
    // track go on, and from then on only the rider ends it.
    func startOrConvertToSortie(at date: Date = .now) {
        guard let ride = activeRide else {
            startSortie(at: date)
            return
        }
        guard ride.kind == .auto else { return }
        activeRide?.kind = .sortie
        detector.reset()
    }

    // Ends the ride where the app cannot ask. One under 100 m waits for the rider's decision, as a short
    // auto-detected ride does.
    func endRideOutsideTheApp(at date: Date = .now) {
        guard let activeRide else { return }
        guard isActiveRideShort else {
            endRide(saving: true, at: date)
            return
        }
        if activeRide.kind == .auto {
            autoRideEndedForConnection = true
        }
        let ride = makeRide(activeRide, track: track, endingAt: date)
        finishRecording()
        hold(ride, reason: .rider)
    }

    func endRide(saving: Bool, at date: Date = .now) {
        guard let activeRide else { return }
        if activeRide.kind == .auto {
            autoRideEndedForConnection = true
        }
        let ride = makeRide(activeRide, track: track, endingAt: date)
        finishRecording()
        if saving {
            save(ride)
        } else {
            discard(ride, at: date)
        }
        onRideEvent?(.ended(ride, saving ? .saved : .discarded))
    }

    func resolvePendingShortRide(saving: Bool, at date: Date = .now) {
        guard let pendingShortRide else { return }
        self.pendingShortRide = nil
        if saving {
            save(pendingShortRide.ride)
        } else {
            discard(pendingShortRide.ride, at: date)
        }
    }

    func forgetDiscardedRide() {
        discardedRide = nil
    }

    func undoDiscard() {
        guard let discardedRide else { return }
        self.discardedRide = nil
        save(discardedRide.ride)
    }

    func apply(_ update: BikeStatus, at date: Date = .now) {
        status = update
        if update.connection != .connected {
            autoRideEndedForConnection = false
        }
        if let ride = activeRide {
            recordRidingMode(since: ride.startedAt, at: date)
        }
        updateLocationDemand()
    }

    // Keeps the mode at the start of the recording and every change after it. A disconnect records nothing;
    // a reconnect in the same mode adds no entry.
    private func recordRidingMode(since start: Date, at date: Date) {
        guard status.connection == .connected, let telemetry = status.telemetry, let mode = telemetry.ridingMode,
              modeChanges.last?.mode != mode else { return }
        let changedAt = telemetry.ridingModeChangedAt.map { max($0, start) } ?? date
        modeChanges.append(RideModeChange(date: modeChanges.isEmpty ? start : max(changedAt, modeChanges.last?.date ?? start), mode: mode))
    }

    func apply(_ fix: LocationFix) {
        lastFix = fix
    }

    func tick(at now: Date) {
        if let discardedRide, now >= discardedRide.expiresAt {
            self.discardedRide = nil
        }
        let sample = sample(at: now)
        let isConnected = status.connection == .connected

        if let ride = activeRide {
            track.append(sample)
            activeRide?.distanceMetres = track.distance
            if let speed = sample.speed, speed > ride.topSpeed ?? 0 {
                activeRide?.topSpeed = speed
            }
            // The last fix counts even when old: iOS sends few or no fixes while the phone stands still.
            if ride.kind == .auto, let end = detector.end(at: now, isConnected: isConnected, gpsSpeedKmh: lastFix?.speedKmh) {
                finishAutomatically(ride, at: end)
            }
        } else if canDetect {
            preRoll.append(sample)
            if let since = detector.start(at: now, isConnected: isConnected, gpsSpeedKmh: sample.gpsSpeed) {
                begin(.auto, at: since, track: RideTrack(samples: preRoll.samples(from: since)))
            } else if let first = preRoll.samples.first, now.timeIntervalSince(first.timestamp) > Self.preRollDuration {
                preRoll = RideTrack(samples: preRoll.samples(from: now.addingTimeInterval(-Self.preRollDuration)))
            }
        } else {
            preRoll = RideTrack()
            detector.reset()
        }
        updateLocationDemand()
    }

    private var canDetect: Bool {
        status.connection == .connected && !autoRideEndedForConnection && detectsRidesAutomatically()
    }

    private func observeBike() async {
        for await update in bikeService.statusUpdates() {
            apply(update)
        }
    }

    private func observeLocation() async {
        for await fix in locationProvider.locationUpdates() {
            apply(fix)
        }
    }

    private func runClock() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.sampleInterval)
            tick(at: .now)
        }
    }

    private func updateLocationDemand() {
        let needsLocation = activeRide != nil || canDetect
        if needsLocation {
            locationProvider.requestAuthorization()
        }
        locationProvider.setUpdating(needsLocation)
    }

    private func begin(_ kind: Ride.Kind, at date: Date, track: RideTrack) {
        self.track = track
        preRoll = RideTrack()
        detector.reset()
        let ride = ActiveRide(kind: kind, startedAt: date, distanceMetres: track.distance, topSpeed: track.samples.compactMap(\.speed).max())
        activeRide = ride
        modeChanges = []
        recordRidingMode(since: date, at: date)
        isRideScreenPresented = true
        updateLocationDemand()
        onRideEvent?(.started(ride))
    }

    private func finishAutomatically(_ activeRide: ActiveRide, at end: RideDetector.End) {
        let endDate = max(end.date, activeRide.startedAt)
        let trimmed = track.trimmed(through: endDate)
        let ride = makeRide(activeRide, track: trimmed, endingAt: endDate)
        finishRecording()
        if trimmed.distance < Self.shortRideMetres {
            hold(ride, reason: end.reason)
        } else {
            save(ride)
            onRideEvent?(.ended(ride, .saved))
        }
    }

    private func hold(_ ride: Ride, reason: RideDetector.EndReason) {
        pendingShortRide = PendingShortRide(ride: ride, reason: reason)
        onRideOutcome?(ride, .awaitingDecision)
        onRideEvent?(.ended(ride, .awaitingDecision))
    }

    private func finishRecording() {
        activeRide = nil
        modeChanges = []
        isRideScreenPresented = false
        track = RideTrack()
        preRoll = RideTrack()
        detector.reset()
        updateLocationDemand()
    }

    private func makeRide(_ activeRide: ActiveRide, track: RideTrack, endingAt endDate: Date) -> Ride {
        let statistics = RideStatistics(samples: track.samples)
        let samples: Data?
        do {
            samples = try RideSampleCodec.compress(track.samples)
        } catch {
            logger.error("Could not encode ride samples: \(error.localizedDescription)")
            samples = nil
        }
        return Ride(
            kind: activeRide.kind,
            startDate: activeRide.startedAt,
            endDate: endDate,
            distance: track.distance,
            duration: statistics.movingTime,
            averageSpeed: statistics.averageSpeed,
            topSpeed: statistics.topSpeed,
            best0to60: statistics.best0to60,
            maxRPM: statistics.maxRPM,
            samples: samples,
            ridingModeChanges: RideModeChange.encode(modeChanges.filter { $0.date <= endDate })
        )
    }

    private func discard(_ ride: Ride, at date: Date) {
        discardedRide = DiscardedRide(ride: ride, expiresAt: date.addingTimeInterval(Self.undoDiscardWindow))
        onRideOutcome?(ride, .discarded)
    }

    private func save(_ ride: Ride) {
        ride.bikeID = Bike.activeID(in: modelContext)
        modelContext.insert(ride)
        do {
            try modelContext.save()
            lastSavedRideID = ride.id
            onRideOutcome?(ride, .saved)
        } catch {
            logger.error("Could not save ride: \(error.localizedDescription)")
        }
    }

    private func sample(at date: Date) -> RideSample {
        let fix = lastFix.flatMap { date.timeIntervalSince($0.timestamp) <= Self.maxFixAge ? $0 : nil }
        let telemetry = status.telemetry
        return RideSample(
            timestamp: date,
            latitude: fix?.latitude,
            longitude: fix?.longitude,
            gpsSpeed: fix?.speedKmh,
            course: fix?.course,
            horizontalAccuracy: fix?.horizontalAccuracy,
            bikeSpeed: telemetry.map { Double($0.speedKmh) },
            rpm: telemetry?.rpm,
            gear: telemetry?.gear.map { gear in
                switch gear {
                case .neutral: 0
                case .engaged(let number): number
                }
            }
        )
    }
}
