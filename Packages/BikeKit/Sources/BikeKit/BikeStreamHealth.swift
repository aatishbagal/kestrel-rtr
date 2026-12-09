import Foundation

// How the 5501 stream behaves after START in one connection. A stall is a notice only: nothing is resent
// and Kestrel does not reconnect.
public struct BikeStreamHealth: Hashable, Sendable {
    public static let rateWindow = Duration.seconds(5)
    public static let stallThreshold = Duration.seconds(3)
    public static let checkInterval = Duration.seconds(1)

    public struct Stall: Hashable, Sendable {
        public let silentSince: Date
        public let noticedAt: Date
        public internal(set) var endedAt: Date?
    }

    public struct RateSample: Hashable, Sendable {
        public let date: Date
        public let recordsPerSecond: Double
    }

    public let startSentAt: Date
    public internal(set) var firstRecordAt: Date?
    public internal(set) var lastRecordAt: Date?
    public internal(set) var recordCount = 0
    public internal(set) var stalls: [Stall] = []
    public internal(set) var rateSamples: [RateSample] = []
    var recentRecords: [Date] = []
    var lastRateSampleAt: Date

    public init(startSentAt: Date) {
        self.startSentAt = startSentAt
        lastRateSampleAt = startSentAt
    }

    public var secondsToFirstRecord: TimeInterval? {
        firstRecordAt.map { $0.timeIntervalSince(startSentAt) }
    }

    public var isStalled: Bool {
        stalls.last.map { $0.endedAt == nil } ?? false
    }

    // Records received in the last five seconds, per second. Before five seconds have passed since START,
    // over the time since START.
    public func recordsPerSecond(at now: Date) -> Double {
        let span = min(Self.rateWindow.timeInterval, now.timeIntervalSince(startSentAt))
        guard span > 0 else { return 0 }
        let from = now.addingTimeInterval(-Self.rateWindow.timeInterval)
        let count = recentRecords.filter { $0 > from && $0 <= now }.count
        return Double(count) / span
    }

    public func silence(at now: Date) -> TimeInterval {
        max(now.timeIntervalSince(lastRecordAt ?? startSentAt), 0)
    }

    public func isSilentTooLong(at now: Date) -> Bool {
        silence(at: now) >= Self.stallThreshold.timeInterval
    }

    // Returns the stall the records ended, if any.
    mutating func record(_ count: Int, at date: Date) -> Stall? {
        guard count > 0 else { return nil }
        firstRecordAt = firstRecordAt ?? date
        lastRecordAt = date
        recordCount += count
        recentRecords.append(contentsOf: repeatElement(date, count: count))
        let from = date.addingTimeInterval(-Self.rateWindow.timeInterval)
        recentRecords.removeAll { $0 <= from }
        guard let index = stalls.indices.last, stalls[index].endedAt == nil else { return nil }
        stalls[index].endedAt = date
        return stalls[index]
    }

    mutating func noticeStall(at now: Date) -> Stall? {
        guard !isStalled, isSilentTooLong(at: now) else { return nil }
        let stall = Stall(silentSince: lastRecordAt ?? startSentAt, noticedAt: now)
        stalls.append(stall)
        return stall
    }

    mutating func sampleRate(at now: Date) -> RateSample? {
        guard now.timeIntervalSince(lastRateSampleAt) >= Self.rateWindow.timeInterval else { return nil }
        let sample = RateSample(date: now, recordsPerSecond: recordsPerSecond(at: now))
        rateSamples.append(sample)
        lastRateSampleAt = now
        return sample
    }
}

extension BLEBikeService {
    public var streamHealth: BikeStreamHealth? {
        trialSessions.last?.streamHealth
    }

    func beginStreamHealth(at date: Date) {
        guard let session = openSession, session.streamHealth == nil else { return }
        updateOpenSession { $0.streamHealth = BikeStreamHealth(startSentAt: date) }
        healthTask?.cancel()
        healthTask = Task { [weak self] in
            await self?.watchStreamHealth(session: session.id)
        }
    }

    private func watchStreamHealth(session id: Int) async {
        while true {
            do {
                try await clock.sleep(BikeStreamHealth.checkInterval)
            } catch {
                return
            }
            guard !Task.isCancelled, phase == .connected, openSession?.id == id else { return }
            checkStreamHealth()
        }
    }

    func checkStreamHealth() {
        guard phase == .connected, var health = openSession?.streamHealth else { return }
        let now = clock.now()
        let stall = health.noticeStall(at: now)
        let sample = health.sampleRate(at: now)
        updateOpenSession { $0.streamHealth = health }
        if let stall {
            let silent = Self.seconds(now.timeIntervalSince(stall.silentSince))
            log(.event, "Stream stall: no record for \(silent) s while connected. Nothing was resent and Kestrel did not reconnect.")
        }
        if let sample {
            log(.event, "Stream health: \(sample.recordsPerSecond.formatted(.number.precision(.fractionLength(1)))) records per second over the last 5 s")
        }
    }

    func recordStreamRecords(_ count: Int, at date: Date) {
        guard count > 0, var health = openSession?.streamHealth else { return }
        let isFirst = health.firstRecordAt == nil
        let ended = health.record(count, at: date)
        updateOpenSession { $0.streamHealth = health }
        if isFirst, let seconds = health.secondsToFirstRecord {
            log(.event, "Stream health: first record \(Int((seconds * 1000).rounded())) ms after START")
        }
        if let ended {
            log(.event, "Stream resumed after \(Self.seconds(date.timeIntervalSince(ended.silentSince))) s without records")
        }
    }

    static func seconds(_ interval: TimeInterval) -> String {
        interval.formatted(.number.precision(.fractionLength(1)))
    }
}
