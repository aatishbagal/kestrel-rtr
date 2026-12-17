import BikeProtocol
import Foundation

// The rider name for the cluster greeting (prompt 3.7). Exactly one M write to 5502 per call, made only
// from the Settings screen after the owner confirms. Never from the opening sequence, a connect, reconnect,
// restore or launch, never queued, repeated or retried, and only while the stream is live.
public enum RiderNameSend {
    public static let cooldown = Duration.seconds(10)

    // "M record sent (rider name, 5 characters)", for the mock path, which never reaches a transport.
    static func mockNote(_ name: RiderName) -> String {
        "M record sent (rider name, \(name.count) characters) to the mock bike only. Nothing reached a real bike."
    }

    static func refusedNote(_ name: RiderName, _ error: BikeWriteError) -> String {
        "M record (rider name, \(name.count) characters) not sent. \(error.message)"
    }

    static func isCoolingDown(lastSentAt: Date?, now: Date) -> Bool {
        guard let lastSentAt else { return false }
        return now.timeIntervalSince(lastSentAt) < cooldown.timeInterval
    }
}

extension BLEBikeService {
    // Why a rider name cannot be sent now, or nil when it can.
    public var riderNameRefusal: BikeWriteError? {
        guard isActive else { return .realSourceNotActive }
        guard phase == .connected, openSession != nil else { return .notConnected }
        guard hasReceivedRecord else { return .notLive }
        guard sendingStep == nil, activeWindow == nil, !isOpeningSequenceActive else { return .busy }
        guard !RiderNameSend.isCoolingDown(lastSentAt: lastRiderNameSentAt, now: clock.now()) else { return .tooSoon }
        return nil
    }

    public func sendRiderName(_ name: RiderName) throws(BikeWriteError) {
        if let refusal = riderNameRefusal {
            log(.event, RiderNameSend.refusedNote(name, refusal))
            throw refusal
        }
        // Counted from the attempt, so a failed write is not followed by another within the cooldown either.
        lastRiderNameSentAt = clock.now()
        try write(.riderNameSetting(name), origin: .riderNameSetting)
        updateOpenSession { session in
            if session.riderNameObservation == nil {
                session.riderNameObservation = RiderNameObservation()
            }
        }
    }
}
