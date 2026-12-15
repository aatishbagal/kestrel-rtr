import Foundation

public enum ServiceReminders {
    // How long before a months-based due date its reminder is shown.
    public static let leadDays = 7

    static let kmPrefix = "garage.service.km."

    public static func dateIdentifier(for name: String) -> String {
        GarageReminders.serviceDatePrefix + key(name)
    }

    public static func kmIdentifier(for name: String) -> String {
        kmPrefix + key(name)
    }

    static func key(_ name: String) -> String {
        ServiceNames.canonical(name).lowercased()
    }

    // One dated reminder per service with a months interval that was logged before.
    public static func dated(
        intervals: [ServiceInterval],
        records: [ServiceLogRecord],
        now: Date,
        calendar: Calendar = .current
    ) -> [GarageReminder] {
        unique(intervals).compactMap { interval in
            let due = ServiceSchedule.due(for: interval.serviceName, records: records, interval: interval, currentOdometerKm: nil, now: now, calendar: calendar)
            guard let dueDate = due.nextDueDate,
                  let date = GarageReminders.fireDate(daysBefore: leadDays, dueDate, calendar: calendar), date > now else { return nil }
            return GarageReminder(
                identifier: dateIdentifier(for: interval.serviceName),
                subject: .service,
                text: "\(due.serviceName) due in \(leadDays) days",
                fireDate: date
            )
        }
    }

    // Two settings can hold the same service after a sync; the first one counts, as in the interval editor.
    static func unique(_ intervals: [ServiceInterval]) -> [ServiceInterval] {
        var seen: Set<String> = []
        return intervals.filter { $0.isSet && seen.insert(key($0.serviceName)).inserted }
    }
}

// Remembers which distance-based reminders were shown, so each service is announced at most once as it becomes due
// soon and once as it becomes overdue. Recording the service or changing its distance starts over.
public struct ServiceReminderLedger: Codable, Hashable, Sendable {
    public struct Announcement: Hashable, Sendable {
        public var identifier: String
        public var text: String
    }

    public struct Changes: Hashable, Sendable {
        public var post: [Announcement] = []
        // Reminders that no longer apply.
        public var remove: [String] = []
    }

    private struct Entry: Codable, Hashable {
        // The service entry and distance the status was worked out from.
        var cycle: String
        var status: Int
    }

    private var entries: [String: Entry] = [:]

    public init() {}

    public mutating func evaluate(
        intervals: [ServiceInterval],
        records: [ServiceLogRecord],
        currentOdometerKm: Double?,
        now: Date
    ) -> Changes {
        var changes = Changes()
        var kept: [String: Entry] = [:]
        for interval in ServiceReminders.unique(intervals) {
            guard let every = interval.everyKm, every > 0 else { continue }
            let key = ServiceReminders.key(interval.serviceName)
            let due = ServiceSchedule.due(
                for: interval.serviceName,
                records: records,
                interval: ServiceInterval(serviceName: interval.serviceName, everyKm: every),
                currentOdometerKm: currentOdometerKm,
                now: now
            )
            guard let lastKm = due.lastDoneKm, let lastDate = due.lastDoneDate else { continue }
            let cycle = "\(lastDate.timeIntervalSinceReferenceDate)|\(lastKm)|\(every)"
            let previous = entries[key].flatMap { $0.cycle == cycle ? $0 : nil }
            let status = due.status ?? .ok
            let shown = previous?.status ?? ServiceDueStatus.ok.rawValue
            if status.rawValue > shown {
                let text = status == .overdue ? "\(due.serviceName) overdue" : "\(due.serviceName) due soon"
                changes.post.append(Announcement(identifier: ServiceReminders.kmIdentifier(for: interval.serviceName), text: text))
            }
            let highest = max(status.rawValue, shown)
            if highest > ServiceDueStatus.ok.rawValue {
                kept[key] = Entry(cycle: cycle, status: highest)
            }
        }
        let posted = Set(changes.post.map(\.identifier))
        changes.remove = entries
            .filter { key, entry in kept[key]?.cycle != entry.cycle }
            .map { ServiceReminders.kmIdentifier(for: $0.key) }
            .filter { !posted.contains($0) }
            .sorted()
        entries = kept
        return changes
    }
}
