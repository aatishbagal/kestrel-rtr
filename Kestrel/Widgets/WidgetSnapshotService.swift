import Foundation
import Observation
import OSLog
import RideActivity
import SwiftData
import UIKit
import WidgetKit

// The only writer of the snapshot that the widgets and controls read. A change inside the 30 second limit is
// written when the limit has passed.
final class WidgetSnapshotService {
    private let store: WidgetSnapshotStore
    private let modelContext: ModelContext
    private let rideRecording: RideRecordingService
    private let bike: () -> LastKnownBike?
    private let theme: () -> Theme
    private let reload: ([WidgetSurface]) -> Void
    private var throttle: WidgetSnapshotThrottle
    private var pendingWrite: Task<Void, Never>?
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "Widgets")

    init(
        store: WidgetSnapshotStore = .shared,
        modelContext: ModelContext,
        rideRecording: RideRecordingService,
        bike: @escaping () -> LastKnownBike?,
        theme: @escaping () -> Theme = { .red },
        reload: @escaping ([WidgetSurface]) -> Void = { WidgetSnapshotService.reloadSystemSurfaces($0) }
    ) {
        self.store = store
        self.modelContext = modelContext
        self.rideRecording = rideRecording
        self.bike = bike
        self.theme = theme
        self.reload = reload
        throttle = WidgetSnapshotThrottle(written: store.load())
    }

    func run() async {
        guard store.isAvailable else {
            logger.notice("The app group is not available: widgets get no data")
            return
        }
        refresh()
        async let records: Void = observeRecords()
        async let values: Void = observeValues()
        _ = await (records, values)
    }

    func refresh(at now: Date = .now) {
        let snapshot = snapshot(at: now)
        pendingWrite?.cancel()
        pendingWrite = nil
        switch throttle.decision(for: snapshot, at: now) {
        case .unchanged:
            return
        case .write:
            write(snapshot, at: now)
        case .wait(let date):
            writeLater(at: date)
        }
    }

    // The rider has just switched the theme on purpose, and it is rare, so it does not wait for the 30 second limit.
    func themeChanged(at now: Date = .now) {
        pendingWrite?.cancel()
        pendingWrite = nil
        write(snapshot(at: now), at: now)
    }

    // The typeface is not in the snapshot. Of the widgets, only the home screen one uses it.
    func typefaceChanged() {
        reload([.home])
    }

    // A ride can end in the background, and iOS suspends the app soon after. Without a background task the widgets
    // would show the ride as recording until the app is opened again. If that time runs out first, the snapshot is
    // written early: it is the only write that can come before the limit has passed.
    private func writeLater(at date: Date) {
        let application = UIApplication.shared
        var background = UIBackgroundTaskIdentifier.invalid
        let finish = {
            guard background != .invalid else { return }
            application.endBackgroundTask(background)
            background = .invalid
        }
        background = application.beginBackgroundTask(withName: "Widget snapshot") { [weak self] in
            self?.writeBeforeSuspension()
            finish()
        }
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, 0)))
            if !Task.isCancelled {
                self?.refresh()
            }
            finish()
        }
    }

    // Before demo mode takes over: a waiting change is written now, and nothing is written after it.
    func suspend() {
        writeBeforeSuspension()
    }

    private func writeBeforeSuspension() {
        guard let pendingWrite else { return }
        pendingWrite.cancel()
        self.pendingWrite = nil
        write(snapshot(at: .now), at: .now)
    }

    func snapshot(at now: Date) -> WidgetSnapshot {
        let bike = bike()
        let recording: WidgetSnapshot.Recording = switch rideRecording.activeRide?.kind {
        case .auto: .ride
        case .sortie: .sortie
        case nil: .idle
        }
        return WidgetSnapshot(
            parked: (try? Place.currentParked(in: modelContext)).map {
                WidgetSnapshot.Location(name: $0.name, latitude: $0.latitude, longitude: $0.longitude)
            },
            fuelBars: bike?.fuelBars,
            fuelReadAt: bike?.fuelReadAt,
            odometerKm: bike?.odometerKm,
            recording: recording,
            week: week(at: now),
            pinned: ((try? Place.pinnedPlaces(in: modelContext)) ?? []).map {
                WidgetSnapshot.PinnedPlace(id: $0.id, name: $0.name, latitude: $0.latitude, longitude: $0.longitude)
            },
            theme: theme()
        )
    }

    private func week(at now: Date) -> WidgetSnapshot.Week? {
        let start = WidgetSnapshot.Week.start(containing: now)
        let descriptor = FetchDescriptor<Ride>(predicate: #Predicate { $0.startDate >= start })
        guard let rides = try? modelContext.fetch(descriptor) else { return nil }
        return .summary(of: rides.map { (start: $0.startDate, distance: $0.distance) }, at: now)
    }

    private func write(_ snapshot: WidgetSnapshot, at now: Date) {
        let affected = WidgetSurface.affected(from: throttle.written, to: snapshot)
        do {
            try store.save(snapshot)
        } catch {
            logger.error("Could not write the widget snapshot")
            return
        }
        throttle.wrote(snapshot, at: now)
        reload(affected)
    }

    // Every change to places and saved rides goes through a save of the store.
    private func observeRecords() async {
        for await _ in NotificationCenter.default.notifications(named: ModelContext.didSave).map({ _ in () }) {
            refresh()
        }
    }

    private struct Values: Equatable {
        let kind: Ride.Kind?
        let fuelBars: Int?
        let odometerKm: Int?
    }

    // The bike reports several times a second, so only a value that the widgets show leads to a refresh.
    private func observeValues() async {
        var previous: Values?
        let changes = Observations { [rideRecording, bike] in
            let values = bike()
            return Values(
                kind: rideRecording.activeRide?.kind,
                fuelBars: values?.fuelBars,
                odometerKm: values?.odometerKm.map { Int($0) }
            )
        }
        for await values in changes where values != previous {
            previous = values
            refresh()
        }
    }

    static func reloadSystemSurfaces(_ surfaces: [WidgetSurface]) {
        for surface in surfaces {
            if surface.isControl {
                ControlCenter.shared.reloadControls(ofKind: surface.kind)
            } else {
                WidgetCenter.shared.reloadTimelines(ofKind: surface.kind)
            }
        }
    }
}
