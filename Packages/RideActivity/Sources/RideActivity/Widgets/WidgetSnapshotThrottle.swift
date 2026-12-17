import Foundation

// Decides when the snapshot is written: only when something shown changed, and at most once every 30 seconds.
public struct WidgetSnapshotThrottle: Sendable {
    public enum Decision: Hashable, Sendable {
        case unchanged
        case write
        case wait(until: Date)
    }

    public static let minimumInterval: TimeInterval = 30

    public private(set) var written: WidgetSnapshot?
    private var writtenAt: Date?

    // Starts from the stored file, so a launch that changes nothing writes nothing.
    public init(written: WidgetSnapshot? = nil) {
        self.written = written
    }

    public func decision(for snapshot: WidgetSnapshot, at now: Date) -> Decision {
        if let written, written.showsTheSame(as: snapshot) { return .unchanged }
        guard let writtenAt, now >= writtenAt else { return .write }
        let earliest = writtenAt.addingTimeInterval(Self.minimumInterval)
        return now >= earliest ? .write : .wait(until: earliest)
    }

    public mutating func wrote(_ snapshot: WidgetSnapshot, at now: Date) {
        written = snapshot
        writtenAt = now
    }
}
