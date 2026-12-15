import SwiftUI

// One switch per kind of notification. The status row and its action below them cover every kind.
struct NotificationSettingsSection: View {
    @AppStorage(SettingsKeys.notifiesRideRecorded) private var notifiesRideRecorded = true
    @AppStorage(SettingsKeys.notifiesDocuments) private var notifiesDocuments = true
    @AppStorage(SettingsKeys.notifiesService) private var notifiesService = true

    @Environment(NotificationService.self) private var notifications: NotificationService?
    @Environment(GarageReminderService.self) private var garageReminders: GarageReminderService?
    @Environment(\.openURL) private var openURL
    @Environment(\.isDemoMode) private var isDemoMode

    var body: some View {
        if isDemoMode {
            SettingsGroup("Notifications") {
                DemoUnavailableRow(title: "Reminders")
            }
        } else {
            switches
        }
    }

    private var switches: some View {
        SettingsGroup("Notifications") {
            SettingsToggle("Ride recorded", isOn: $notifiesRideRecorded)
                .onChange(of: notifiesRideRecorded) { _, isOn in allowIfNeeded(isOn) }
            SettingsToggle("Document reminders", isOn: $notifiesDocuments)
                .onChange(of: notifiesDocuments) { _, isOn in garageSwitchChanged(isOn) }
            SettingsToggle("Service reminders", isOn: $notifiesService)
                .onChange(of: notifiesService) { _, isOn in garageSwitchChanged(isOn) }
            SettingsRow("Allowed by iOS") {
                Text(Self.statusText(notifications?.authorization))
            }
            switch notifications?.authorization {
            case .notDetermined:
                ActionRow("Allow notifications", action: allow)
            case .denied:
                ActionRow("Open Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        openURL(url)
                    }
                }
            case .allowed, nil:
                EmptyView()
            }
        }
        .task {
            await notifications?.refreshAuthorization()
        }
    }

    private func garageSwitchChanged(_ isOn: Bool) {
        garageReminders?.refresh()
        allowIfNeeded(isOn)
    }

    private func allowIfNeeded(_ isOn: Bool) {
        if isOn, notifications?.authorization == .notDetermined {
            allow()
        }
    }

    private func allow() {
        Task {
            await notifications?.requestAuthorization()
        }
    }

    static func statusText(_ authorization: NotificationAuthorization?) -> String {
        switch authorization {
        case .allowed: "Yes"
        case .denied: "No"
        case .notDetermined: "Not asked yet"
        case nil: "—"
        }
    }
}
