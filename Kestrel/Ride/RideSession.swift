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
        let kind: Kind
        let startedAt: Date
    }

    private(set) var status = BikeStatus.disconnected
    private(set) var activeRide: ActiveRide?
    var isRideScreenPresented = false

    private var autoRideEndedForConnection = false

    func observe(_ service: any BikeService) async {
        for await update in service.statusUpdates() {
            apply(update)
        }
    }

    func startSortie() {
        guard activeRide == nil else { return }
        begin(.sortie)
    }

    func endRide() {
        if activeRide?.kind == .auto {
            autoRideEndedForConnection = true
        }
        activeRide = nil
        isRideScreenPresented = false
    }

    private func apply(_ update: BikeStatus) {
        status = update
        if update.connection != .connected {
            autoRideEndedForConnection = false
            if activeRide?.kind == .auto {
                activeRide = nil
                isRideScreenPresented = false
            }
        } else if activeRide == nil, !autoRideEndedForConnection, let telemetry = update.telemetry, telemetry.speedKmh > 0 {
            begin(.auto)
        }
    }

    private func begin(_ kind: Kind) {
        activeRide = ActiveRide(kind: kind, startedAt: .now)
        isRideScreenPresented = true
    }
}
