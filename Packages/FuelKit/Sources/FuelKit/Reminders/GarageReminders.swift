import Foundation

// A notification to show on a given day. Its text holds a document's title or a service's name and nothing else.
public struct GarageReminder: Hashable, Sendable, Identifiable {
    public enum Subject: Hashable, Sendable {
        case document(UUID)
        case service
    }

    public var identifier: String
    public var subject: Subject
    public var text: String
    public var fireDate: Date

    public var id: String { identifier }
}

public enum GarageReminders {
    // Every dated reminder is shown at this hour, local time.
    public static let hour = 9
    // iOS keeps 64 pending notifications per app and drops the rest. Kestrel stays below that and refills at
    // launch, so reminders further away wait their turn.
    public static let pendingBudget = 48

    public static let documentPrefix = "garage.document."
    public static let serviceDatePrefix = "garage.service.date."

    // The nearest reminders that are still ahead, within the budget.
    public static func plan(_ reminders: [GarageReminder], now: Date, budget: Int = pendingBudget) -> [GarageReminder] {
        Array(
            reminders
                .filter { $0.fireDate > now }
                .sorted { ($0.fireDate, $0.identifier) < ($1.fireDate, $1.identifier) }
                .prefix(max(budget, 0))
        )
    }

    // The reminder hour on the day `days` before the given one.
    static func fireDate(daysBefore days: Int, _ date: Date, calendar: Calendar) -> Date? {
        calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: date))
            .flatMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) }
    }
}

public enum DocumentReminders {
    // Days before the expiry date. Zero is the day itself.
    public static let leadDays = [30, 7, 1, 0]

    public static func identifier(for id: UUID, leadDays: Int) -> String {
        "\(GarageReminders.documentPrefix)\(id.uuidString).\(leadDays)"
    }

    // Everything a document may have asked iOS to show, for removing it.
    public static func identifiers(for id: UUID) -> [String] {
        leadDays.map { identifier(for: id, leadDays: $0) }
    }

    public static func text(title: String, leadDays: Int) -> String {
        switch leadDays {
        case 0: "\(title) expires today"
        case 1: "\(title) expires tomorrow"
        default: "\(title) expires in \(leadDays) days"
        }
    }

    // Only days still ahead. None for archived documents or with reminders off.
    public static func reminders(for document: DocumentRecord, now: Date, calendar: Calendar = .current) -> [GarageReminder] {
        guard document.remindersEnabled, !document.isArchived else { return [] }
        return leadDays.compactMap { lead in
            guard let date = GarageReminders.fireDate(daysBefore: lead, document.expiryDate, calendar: calendar), date > now else { return nil }
            return GarageReminder(
                identifier: identifier(for: document.id, leadDays: lead),
                subject: .document(document.id),
                text: text(title: document.title, leadDays: lead),
                fireDate: date
            )
        }
    }
}
