import OSLog
import UIKit
import UserNotifications

nonisolated enum NotificationAuthorization: Hashable, Sendable {
    case notDetermined
    case denied
    case allowed
}

nonisolated struct LocalNotification: Hashable, Sendable {
    let identifier: String
    let title: String
    let body: String
    let threadIdentifier: String
    let route: AppRoute
}

// Shown by iOS at a local date and time, whether or not Kestrel is running.
nonisolated struct ScheduledNotification: Hashable, Sendable {
    let notification: LocalNotification
    let date: DateComponents
}

// Keeps UserNotifications out of NotificationService so it can be tested with a fake.
protocol NotificationHosting: AnyObject {
    // Called when a notification is tapped, also when the tap launched the app.
    var onOpen: ((AppRoute) -> Void)? { get set }
    func authorization() async -> NotificationAuthorization
    func requestAuthorization() async -> NotificationAuthorization
    func post(_ notification: LocalNotification)
    // Makes these the only pending notifications whose identifiers start with one of the prefixes.
    func replaceScheduled(identifierPrefixes: [String], with notifications: [ScheduledNotification]) async
    // Both remove pending and delivered notifications.
    func remove(identifiers: [String])
    func remove(threadIdentifier: String) async
}

// Local notifications only: nothing here registers for or handles remote ones.
final class SystemNotificationHost: NSObject, NotificationHosting {
    var onOpen: ((AppRoute) -> Void)?

    private let center = UNUserNotificationCenter.current()
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "Notifications")

    // Create this while the app launches: iOS only delivers the tap that launched the app to a delegate that
    // is already set when launching finishes.
    override init() {
        super.init()
        center.delegate = self
    }

    func authorization() async -> NotificationAuthorization {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .allowed
        }
    }

    func requestAuthorization() async -> NotificationAuthorization {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            logger.error("Could not ask for notifications: \(error.localizedDescription)")
        }
        return await authorization()
    }

    // A ride usually ends in the background just as location updates stop, so the app holds a background task
    // until iOS has taken the request. Without permission iOS refuses it, which is only logged.
    func post(_ notification: LocalNotification) {
        let request = UNNotificationRequest(identifier: notification.identifier, content: Self.content(of: notification), trigger: nil)
        let application = UIApplication.shared
        var background = UIBackgroundTaskIdentifier.invalid
        let finish = {
            guard background != .invalid else { return }
            application.endBackgroundTask(background)
            background = .invalid
        }
        background = application.beginBackgroundTask(withName: "Post notification") { finish() }
        Task {
            do {
                try await center.add(request)
            } catch {
                logger.error("Could not post a notification: \(error.localizedDescription)")
            }
            finish()
        }
    }

    func replaceScheduled(identifierPrefixes: [String], with notifications: [ScheduledNotification]) async {
        let wanted = Set(notifications.map(\.notification.identifier))
        let stale = await center.pendingNotificationRequests().map(\.identifier).filter { identifier in
            !wanted.contains(identifier) && identifierPrefixes.contains { identifier.hasPrefix($0) }
        }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        for scheduled in notifications {
            let trigger = UNCalendarNotificationTrigger(dateMatching: scheduled.date, repeats: false)
            let request = UNNotificationRequest(
                identifier: scheduled.notification.identifier,
                content: Self.content(of: scheduled.notification),
                trigger: trigger
            )
            do {
                try await center.add(request)
            } catch {
                logger.error("Could not schedule a notification: \(error.localizedDescription)")
            }
        }
    }

    private static func content(of notification: LocalNotification) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.threadIdentifier = notification.threadIdentifier
        content.userInfo = notification.route.userInfo
        return content
    }

    func remove(identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    func remove(threadIdentifier: String) async {
        let pending = await center.pendingNotificationRequests().filter { $0.content.threadIdentifier == threadIdentifier }
        let delivered = await center.deliveredNotifications().filter { $0.request.content.threadIdentifier == threadIdentifier }
        remove(identifiers: pending.map(\.identifier) + delivered.map(\.request.identifier))
    }
}

extension SystemNotificationHost: UNUserNotificationCenterDelegate {
    // Nothing is shown over the open app.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let route = AppRoute(userInfo: notification.request.content.userInfo)
        completionHandler(route?.staysInNotificationCenter == true ? [.list] : [])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let route = AppRoute(userInfo: response.notification.request.content.userInfo) {
            Task { @MainActor in
                onOpen?(route)
            }
        }
        completionHandler()
    }
}
