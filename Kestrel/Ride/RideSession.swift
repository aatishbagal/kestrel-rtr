import BikeKit
import Foundation
import Observation

// UI-only ride state until milestone 6 adds real recording; nothing here is stored.
@MainActor
@Observable
final class RideSession {
    enum Kind {
        case auto
        case sortie
    }

    struct ActiveRide {
        let id = UUID()
        let kind: Kind
        let startedAt: Date
        // Integrated from bike speed until milestone 6 records GPS or odometer distance.
        var distanceMetres: Double = 0
    }

    static let shortRideMetres = 100.0

    private(set) var status = BikeStatus.disconnected
    private(set) var activeRide: ActiveRide?
    // A short auto ride that ended on disconnect, held until the rider decides; in memory only until milestone 6.
    private(set) var pendingShortRide: ActiveRide?
    var isRideScreenPresented = false

    private var autoRideEndedForConnection = false
    private var lastSample: (date: Date, speedKmh: Int)?

    var isActiveRideShort: Bool {
        (activeRide?.distanceMetres ?? 0) < Self.shortRideMetres
    }

    // Saving and discarding are the same until rides are stored in milestone 6.
    func resolvePendingShortRide() {
        pendingShortRide = nil
    }

    func observe(_ service: any BikeService) async {
        for await update in service.statusUpdates() {
            apply(update)
        }
    }

    func startSortie() {
        guard activeRide == nil else { return }
        begin(.sortie)
    }

    // Saving and discarding are the same until rides are stored in milestone 6.
    func endRide() {
        if activeRide?.kind == .auto {
            autoRideEndedForConnection = true
        }
        activeRide = nil
        isRideScreenPresented = false
    }

    private func apply(_ update: BikeStatus) {
        accumulateDistance(until: .now)
        status = update
        lastSample = update.telemetry.map { (.now, $0.speedKmh) }

        if update.connection != .connected {
            autoRideEndedForConnection = false
            if activeRide?.kind == .auto {
                if isActiveRideShort {
                    pendingShortRide = activeRide
                }
                activeRide = nil
                isRideScreenPresented = false
            }
        } else if activeRide == nil, !autoRideEndedForConnection, let telemetry = update.telemetry, telemetry.speedKmh > 0 {
            begin(.auto)
        }
    }

    private func accumulateDistance(until date: Date) {
        guard activeRide != nil, let lastSample else { return }
        let seconds = date.timeIntervalSince(lastSample.date)
        activeRide?.distanceMetres += Double(lastSample.speedKmh) / 3.6 * seconds
    }

    private func begin(_ kind: Kind) {
        activeRide = ActiveRide(kind: kind, startedAt: .now)
        isRideScreenPresented = true
    }
}
