import Foundation
import Observation
import SwiftData

// Deleting a ride hides it straight away but only removes it from the store once the undo window
// ends, so Undo needs no copy of the ride. If the app quits before then, the ride is kept.
@MainActor
@Observable
final class RideDeletion {
    struct Pending: Identifiable {
        let id = UUID()
        let ride: Ride
        let expiresAt: Date
    }

    static let undoWindow = RideRecordingService.undoDiscardWindow

    private(set) var pending: Pending?
    // Called once the ride is really gone from the store, not while it can still be undone.
    @ObservationIgnored var onRideDeleted: ((UUID) -> Void)?

    @ObservationIgnored private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func isHidden(_ ride: Ride) -> Bool {
        pending?.ride.persistentModelID == ride.persistentModelID
    }

    func delete(_ ride: Ride, at date: Date = .now) {
        commit()
        pending = Pending(ride: ride, expiresAt: date.addingTimeInterval(Self.undoWindow))
    }

    func undo() {
        pending = nil
    }

    func commit() {
        guard let pending else { return }
        self.pending = nil
        let rideID = pending.ride.id
        modelContext.delete(pending.ride)
        try? modelContext.save()
        onRideDeleted?(rideID)
    }

    func tick(at now: Date) {
        if let pending, now >= pending.expiresAt {
            commit()
        }
    }
}

extension Array where Element == Ride {
    func excludingPendingDeletion(_ deletion: RideDeletion?) -> [Ride] {
        guard let deletion, deletion.pending != nil else { return self }
        return filter { !deletion.isHidden($0) }
    }
}
