import SwiftUI

// One switch per kind of notification. The status row and its action below them cover every kind.
struct NotificationSettingsSection: View {
    @AppStorage(SettingsKeys.notifiesRideRecorded) private var notifiesRideRecorded = true

    @Environment(NotificationService.self) private var notifications: NotificationService?
    @Environment(\.openURL) private var openURL

    var body: some View {
        SettingsGroup("Notifications") {
            SettingsToggle("Ride recorded", isOn: $notifiesRideRecorded)
                .onChange(of: notifiesRideRecorded) { _, isOn in
                    if isOn, notifications?.authorization == .notDetermined {
                        allow()
                    }
                }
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
