import FuelKit
import Foundation
import Observation
import OSLog
import SwiftData

// Keeps the document and service reminders in step with the records. Dated reminders are handed to iOS ahead of
// time; distance-based ones are posted when the odometer Kestrel already stores passes a limit. Only the rider's
// own intervals and records are used, never the bike's service data.
@Observable
final class GarageReminderService {
    @ObservationIgnored private let notifications: NotificationService
    @ObservationIgnored private let modelContext: ModelContext
    @ObservationIgnored private let defaults: UserDefaults
    // The real bike's last stored odometer. Demo values never reach a reminder.
    @ObservationIgnored private let odometerKm: () -> Double?
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var lastEvaluatedKm: Int?
    @ObservationIgnored private var isRefreshQueued = false
    @ObservationIgnored private var scheduling: Task<Void, Never>?
    @ObservationIgnored private var saveObserver: (any NSObjectProtocol)?
    @ObservationIgnored private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "Reminders")

    init(
        notifications: NotificationService,
        modelContext: ModelContext,
        defaults: UserDefaults = .standard,
        calendar: Calendar = .autoupdatingCurrent,
        now: @escaping () -> Date = { .now },
        odometerKm: @escaping () -> Double?
    ) {
        self.notifications = notifications
        self.modelContext = modelContext
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        self.odometerKm = odometerKm
        notifications.onAuthorizationChanged = { [weak self] in self?.refresh() }
        observeSaves()
    }

    isolated deinit {
        if let saveObserver {
            NotificationCenter.default.removeObserver(saveObserver)
        }
    }

    // Any save in the rider's store (a sheet, an import, an ended ride) can change what is due. Demo data has a
    // store of its own and is left out.
    private func observeSaves() {
        let container = ObjectIdentifier(modelContext.container)
        saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { [weak self] notification in
            guard let saved = notification.object as? ModelContext, ObjectIdentifier(saved.container) == container else { return }
            Task { @MainActor in self?.queueRefresh() }
        }
    }

    private func queueRefresh() {
        guard !isRefreshQueued else { return }
        isRefreshQueued = true
        Task {
            isRefreshQueued = false
            refresh()
        }
    }

    // Works everything out again: after a change, a new permission or switch, and at launch, when reminders that
    // did not fit the budget before take the places that came free.
    func refresh() {
        guard notifications.authorization != nil else { return }
        schedule(plannedReminders())
        evaluateDistance()
    }

    // Called with every odometer the app stores; the records are only read once per whole kilometre.
    func odometerChanged(to km: Double) {
        let whole = Int(km)
        guard whole != lastEvaluatedKm else { return }
        evaluateDistance()
    }

    // Takes back what a document has already shown or asked for. The refresh that follows its save schedules it
    // again if it still applies.
    func documentChanged(_ id: UUID) {
        notifications.remove(identifiers: DocumentReminders.identifiers(for: id))
        queueRefresh()
    }

    func plannedReminders() -> [GarageReminder] {
        guard notifications.authorization == .allowed else { return [] }
        let now = now()
        var reminders: [GarageReminder] = []
        if isOn(SettingsKeys.notifiesDocuments) {
            let documents = fetch(BikeDocument.self).map(\.record)
            reminders += documents.flatMap { DocumentReminders.reminders(for: $0, now: now, calendar: calendar) }
        }
        if isOn(SettingsKeys.notifiesService) {
            reminders += ServiceReminders.dated(
                intervals: fetch(ServiceIntervalSetting.self).map(\.interval),
                records: fetch(ServiceRecord.self).map(\.record),
                now: now,
                calendar: calendar
            )
        }
        return GarageReminders.plan(reminders, now: now)
    }

    // One change at a time and in order, so an older plan never replaces a newer one.
    private func schedule(_ reminders: [GarageReminder]) {
        let scheduled = reminders.map { reminder in
            ScheduledNotification(
                notification: notification(identifier: reminder.identifier, text: reminder.text, subject: reminder.subject),
                date: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
            )
        }
        let previous = scheduling
        scheduling = Task { [notifications] in
            await previous?.value
            await notifications.replaceScheduled(
                identifierPrefixes: [GarageReminders.documentPrefix, GarageReminders.serviceDatePrefix],
                with: scheduled
            )
        }
    }

    // While reminders cannot be shown nothing is evaluated, so a transition is announced once they can be.
    private func evaluateDistance() {
        guard notifications.authorization == .allowed, isOn(SettingsKeys.notifiesService) else { return }
        let bikeKm = odometerKm()
        lastEvaluatedKm = bikeKm.map { Int($0) }
        let services = fetch(ServiceRecord.self).map(\.record)
        let stored = ledger
        var updated = stored
        let changes = updated.evaluate(
            intervals: fetch(ServiceIntervalSetting.self).map(\.interval),
            records: services,
            currentOdometerKm: ServiceSchedule.currentOdometerKm(bike: bikeKm, fills: fetch(FuelFill.self).map(\.record), services: services),
            now: now()
        )
        if updated != stored {
            ledger = updated
        }
        if !changes.remove.isEmpty {
            notifications.remove(identifiers: changes.remove)
        }
        for announcement in changes.post {
            notifications.post(notification(identifier: announcement.identifier, text: announcement.text, subject: .service))
        }
    }

    private func notification(identifier: String, text: String, subject: GarageReminder.Subject) -> LocalNotification {
        let route = switch subject {
        case .document(let id): AppRoute.document(id)
        case .service: AppRoute.service
        }
        return LocalNotification(identifier: identifier, title: text, body: "", threadIdentifier: "garage", route: route)
    }

    private var ledger: ServiceReminderLedger {
        get {
            defaults.data(forKey: SettingsKeys.serviceReminderLedger)
                .flatMap { try? JSONDecoder().decode(ServiceReminderLedger.self, from: $0) } ?? ServiceReminderLedger()
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: SettingsKeys.serviceReminderLedger)
        }
    }

    private func isOn(_ key: String) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    private func fetch<Model: PersistentModel>(_ type: Model.Type) -> [Model] {
        do {
            return try modelContext.fetch(FetchDescriptor<Model>())
        } catch {
            logger.error("Could not read records for reminders")
            return []
        }
    }
}
