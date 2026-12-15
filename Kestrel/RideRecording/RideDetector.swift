import Foundation

struct RideDetector {
    struct Thresholds {
        var startSpeedKmh = 10.0
        var startDuration: TimeInterval = 30
        var stoppedSpeedKmh = 3.0
        var stoppedDuration: TimeInterval = 180
        var disconnectedDuration: TimeInterval = 120
    }

    enum EndReason: Equatable {
        case disconnected
        case stopped
        // Ended from a widget or a control, where the app cannot ask about a short ride.
        case rider
    }

    struct End: Equatable {
        let date: Date
        let reason: EndReason
    }

    var thresholds = Thresholds()

    private var movingSince: Date?
    private var disconnectedSince: Date?
    private var stoppedSince: Date?

    // Returns when sustained movement began, once the bike has been connected and moving long enough.
    mutating func start(at now: Date, isConnected: Bool, gpsSpeedKmh: Double?) -> Date? {
        guard isConnected, let gpsSpeedKmh, gpsSpeedKmh >= thresholds.startSpeedKmh else {
            movingSince = nil
            return nil
        }
        let since = movingSince ?? now
        movingSince = since
        return now.timeIntervalSince(since) >= thresholds.startDuration ? since : nil
    }

    // Returns when the ride really ended (the disconnect or the stop), once that has lasted long enough.
    mutating func end(at now: Date, isConnected: Bool, gpsSpeedKmh: Double?) -> End? {
        disconnectedSince = isConnected ? nil : (disconnectedSince ?? now)
        if let gpsSpeedKmh {
            stoppedSince = gpsSpeedKmh < thresholds.stoppedSpeedKmh ? (stoppedSince ?? now) : nil
        }

        var ends: [End] = []
        if let disconnectedSince, now.timeIntervalSince(disconnectedSince) >= thresholds.disconnectedDuration {
            ends.append(End(date: disconnectedSince, reason: .disconnected))
        }
        if let stoppedSince, now.timeIntervalSince(stoppedSince) >= thresholds.stoppedDuration {
            ends.append(End(date: stoppedSince, reason: .stopped))
        }
        return ends.min { $0.date < $1.date }
    }

    mutating func reset() {
        movingSince = nil
        disconnectedSince = nil
        stoppedSince = nil
    }
}
