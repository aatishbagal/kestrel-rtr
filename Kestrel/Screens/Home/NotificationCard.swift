import SwiftUI

// Offers notifications once. iOS asks for permission only when the owner taps Turn on; after that, or after
// closing the card, Settings is the place to change it.
struct NotificationCard: View {
    @AppStorage(SettingsKeys.notificationCardDismissed) private var isDismissed = false
    @AppStorage(SettingsKeys.notifiesRideRecorded) private var notifiesRideRecorded = true

    @Environment(NotificationService.self) private var notifications: NotificationService?

    var body: some View {
        if Self.isShown(authorization: notifications?.authorization, isDismissed: isDismissed, isSwitchedOn: notifiesRideRecorded) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Text("Get a notification when a ride is recorded")
                        .font(.kestrelLabelEmphasized)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button {
                        withAnimation(.smooth) {
                            isDismissed = true
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.kestrelMeta)
                            .foregroundStyle(Color.boneSecondary)
                            .frame(width: 44, height: 44, alignment: .topTrailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss")
                }
                Button {
                    Task {
                        await notifications?.requestAuthorization()
                        isDismissed = true
                    }
                } label: {
                    Chip {
                        Text("Turn on")
                            .font(.kestrelLabelEmphasized)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Turn on notifications")
            }
            .kestrelBox()
            .transition(.opacity)
        }
    }

    static func isShown(authorization: NotificationAuthorization?, isDismissed: Bool, isSwitchedOn: Bool) -> Bool {
        authorization == .notDetermined && !isDismissed && isSwitchedOn
    }
}
