import Foundation

public enum ServiceDueStatus: Int, Hashable, Sendable, Comparable {
    case ok
    case dueSoon
    case overdue

    public static func < (lhs: ServiceDueStatus, rhs: ServiceDueStatus) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// When one service was last done and when it is next due.
public struct ServiceDue: Hashable, Sendable, Identifiable {
    public var serviceName: String
    public var interval: ServiceInterval?
    public var lastDoneDate: Date?
    public var lastDoneKm: Double?
    public var nextDueKm: Double?
    public var nextDueDate: Date?
    // Negative once the distance is passed. Nil without a km interval or a current odometer.
    public var remainingKm: Double?
    // Nil when there is no interval or the service was never logged.
    public var status: ServiceDueStatus?

    public var id: String { serviceName.lowercased() }
}

public enum ServiceSchedule {
    // "Due soon" starts within this share of the interval, or within dueSoonMinimumKm when that is larger.
    // The month part uses the share alone.
    public static let dueSoonFraction = 0.1
    public static let dueSoonMinimumKm = 150.0

    // The bike's last stored odometer, else the highest odometer in any record.
    public static func currentOdometerKm(bike: Double?, fills: [FuelFillRecord], services: [ServiceLogRecord]) -> Double? {
        if let bike, bike > 0 {
            return bike
        }
        let highest = (fills.map(\.odometerKm) + services.map(\.odometerKm)).max()
        return highest.flatMap { $0 > 0 ? $0 : nil }
    }

    public static func dueSoonWindowKm(every km: Int) -> Double {
        max(Double(km) * dueSoonFraction, dueSoonMinimumKm)
    }

    public static func due(
        for name: String,
        records: [ServiceLogRecord],
        interval: ServiceInterval?,
        currentOdometerKm: Double?,
        now: Date,
        calendar: Calendar = .current
    ) -> ServiceDue {
        let interval = interval.flatMap { $0.isSet ? $0 : nil }
        var due = ServiceDue(serviceName: ServiceNames.canonical(name), interval: interval)
        guard let last = records.chronological().last(where: { $0.includes(name) }) else { return due }
        due.lastDoneDate = last.date
        due.lastDoneKm = last.odometerKm
        guard let interval else { return due }

        var statuses: [ServiceDueStatus] = []
        if let every = interval.everyKm, every > 0 {
            let next = last.odometerKm + Double(every)
            due.nextDueKm = next
            if let currentOdometerKm {
                let remaining = next - currentOdometerKm
                due.remainingKm = remaining
                statuses.append(remaining < 0 ? .overdue : remaining <= dueSoonWindowKm(every: every) ? .dueSoon : .ok)
            }
        }
        if let months = interval.everyMonths, months > 0, let next = calendar.date(byAdding: .month, value: months, to: last.date) {
            due.nextDueDate = next
            let length = next.timeIntervalSince(last.date)
            let remaining = next.timeIntervalSince(now)
            statuses.append(remaining < 0 ? .overdue : remaining <= length * dueSoonFraction ? .dueSoon : .ok)
        }
        due.status = statuses.max()
        return due
    }

    // One entry per name with an interval set, the most pressing first, then by name.
    public static func schedule(
        intervals: [ServiceInterval],
        records: [ServiceLogRecord],
        currentOdometerKm: Double?,
        now: Date,
        calendar: Calendar = .current
    ) -> [ServiceDue] {
        intervals.filter(\.isSet)
            .map { due(for: $0.serviceName, records: records, interval: $0, currentOdometerKm: currentOdometerKm, now: now, calendar: calendar) }
            .sorted { lhs, rhs in
                let left = lhs.status ?? .ok
                let right = rhs.status ?? .ok
                if left != right { return left > right }
                return lhs.serviceName.localizedStandardCompare(rhs.serviceName) == .orderedAscending
            }
    }

    // The one to name when there is room for only one: the most pressing status, then the smallest share of its
    // interval left. Nil when nothing with an interval was ever logged.
    public static func next(in schedule: [ServiceDue], now: Date) -> ServiceDue? {
        schedule
            .filter { $0.nextDueKm != nil || $0.nextDueDate != nil }
            .min { lhs, rhs in
                let left = lhs.status ?? .ok
                let right = rhs.status ?? .ok
                return left != right ? left > right : shareLeft(lhs, now: now) < shareLeft(rhs, now: now)
            }
    }

    private static func shareLeft(_ due: ServiceDue, now: Date) -> Double {
        var shares: [Double] = []
        if let remaining = due.remainingKm, let every = due.interval?.everyKm, every > 0 {
            shares.append(remaining / Double(every))
        }
        if let next = due.nextDueDate, let last = due.lastDoneDate, next > last {
            shares.append(next.timeIntervalSince(now) / next.timeIntervalSince(last))
        }
        return shares.min() ?? 1
    }
}
