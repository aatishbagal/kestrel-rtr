import Foundation

public enum DocumentStatus: Hashable, Sendable {
    case valid
    case expiringSoon
    case expired

    public var title: String {
        switch self {
        case .valid: "Valid"
        case .expiringSoon: "Expiring soon"
        case .expired: "Expired"
        }
    }
}

// Expiry is counted in whole calendar days. A document is still good on the day it expires. The rider enters every
// date: Kestrel assumes no validity period.
public enum DocumentExpiry {
    public static let expiringSoonDays = 30

    // Midday on the chosen day, so the day stays the same when the phone's time zone changes a little.
    public static func stored(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
    }

    // Negative once the day has passed.
    public static func daysLeft(until expiry: Date, now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expiry)).day ?? 0
    }

    public static func status(daysLeft: Int) -> DocumentStatus {
        if daysLeft < 0 { return .expired }
        return daysLeft <= expiringSoonDays ? .expiringSoon : .valid
    }

    public static func status(of expiry: Date, now: Date, calendar: Calendar = .current) -> DocumentStatus {
        status(daysLeft: daysLeft(until: expiry, now: now, calendar: calendar))
    }

    public static func text(daysLeft: Int) -> String {
        switch daysLeft {
        case 0: "Expires today"
        case 1: "1 day left"
        case 2...: "\(daysLeft.formatted()) days left"
        case -1: "Expired 1 day ago"
        default: "Expired \((-daysLeft).formatted()) days ago"
        }
    }
}
