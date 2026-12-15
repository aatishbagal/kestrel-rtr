import BikeKit
import Foundation
import RideActivity
import SwiftData
import Testing
@testable import Kestrel

private let start = Date(timeIntervalSince1970: 1_800_000_000)

final class FakeNotificationHost: NotificationHosting {
    var onOpen: ((AppRoute) -> Void)?
    var status = NotificationAuthorization.notDetermined
    var answer = NotificationAuthorization.allowed
    private(set) var requests = 0
    private(set) var posted: [LocalNotification] = []
    private(set) var removed: [String] = []
    private(set) var scheduled: [String: ScheduledNotification] = [:]

    func authorization() async -> NotificationAuthorization {
        status
    }

    func requestAuthorization() async -> NotificationAuthorization {
        requests += 1
        status = answer
        return status
    }

    func post(_ notification: LocalNotification) {
        posted.append(notification)
    }

    func replaceScheduled(identifierPrefixes: [String], with notifications: [ScheduledNotification]) async {
        scheduled = scheduled.filter { key, _ in !identifierPrefixes.contains { key.hasPrefix($0) } }
        for notification in notifications {
            scheduled[notification.notification.identifier] = notification
        }
    }

    func remove(identifiers: [String]) {
        removed += identifiers
        identifiers.forEach { scheduled[$0] = nil }
    }

    func remove(threadIdentifier: String) async {
        removed += posted.filter { $0.threadIdentifier == threadIdentifier }.map(\.identifier)
    }
}

private final class StillLocationProvider: LocationProvider {
    func requestAuthorization() {}
    func setUpdating(_ isUpdating: Bool) {}
    func locationUpdates() -> AsyncStream<LocationFix> {
        AsyncStream { $0.finish() }
    }
    func currentLocation() async -> LocationFix? {
        nil
    }
}

private final class Harness {
    let host = FakeNotificationHost()
    let defaults: UserDefaults
    let context: ModelContext
    let recording: RideRecordingService
    let deletion: RideDeletion
    let service: NotificationService
    private let activity = Activity()

    private final class Activity {
        var isActive = false
    }

    var isAppActive: Bool {
        get { activity.isActive }
        set { activity.isActive = newValue }
    }

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "NotificationTests.\(UUID().uuidString)"))
        context = ModelContext(try ModelContainer.kestrelInMemory())
        recording = RideRecordingService(
            bikeService: MockBikeService(status: .disconnected),
            locationProvider: StillLocationProvider(),
            modelContext: context,
            detectsRidesAutomatically: { true }
        )
        deletion = RideDeletion(modelContext: context)
        let activity = activity
        service = NotificationService(host: host, defaults: defaults, isAppActive: { activity.isActive })
        service.connect(ride: recording, deletion: deletion)
    }

    // An auto-detected ride heading north that ends when the bike disconnects.
    func autoRide(movingSeconds: Int, gpsKmh: Double = 12) {
        let telemetry = BikeTelemetry(speedKmh: Int(gpsKmh), rpm: 3_000, gear: nil)
        var latitude = 10.0
        var now = start
        recording.apply(BikeStatus(connection: .connected, telemetry: telemetry), at: now)
        for _ in 0..<movingSeconds {
            now += 1
            latitude += gpsKmh / 3.6 / 111_000
            recording.apply(LocationFix(timestamp: now, latitude: latitude, longitude: 20, speedKmh: gpsKmh, course: 0, horizontalAccuracy: 5))
            recording.tick(at: now)
        }
        recording.apply(.disconnected, at: now)
        for _ in 0..<130 {
            now += 1
            recording.tick(at: now)
        }
    }

    func savedRides() throws -> [Ride] {
        try context.fetch(FetchDescriptor<Ride>())
    }
}

@Suite struct RideRecordedNotificationTests {
    @Test func anAutoRideThatEndsInTheBackgroundIsAnnouncedOnce() throws {
        let harness = try Harness()
        harness.autoRide(movingSeconds: 120)

        let ride = try #require(try harness.savedRides().first)
        let notification = try #require(harness.host.posted.first)
        #expect(harness.host.posted.count == 1)
        #expect(notification.title == "\(ride.name) recorded")
        #expect(notification.body.contains(RideActivityFormatting.rideDistance(ride.distance)))
        #expect(notification.threadIdentifier == "rides")
        #expect(notification.identifier == RideNotification.identifier(for: ride.id))
        #expect(notification.route == .ride(ride.id))

        harness.service.rideFinished(ride, outcome: .saved)
        #expect(harness.host.posted.count == 1)
    }

    @Test func aSortieEndedInTheBackgroundIsAnnounced() throws {
        let harness = try Harness()
        harness.recording.startSortie(at: start)
        harness.recording.endRide(saving: true, at: start + 600)
        #expect(harness.host.posted.count == 1)
    }

    @Test func nothingIsPostedWhileTheAppIsActive() throws {
        let harness = try Harness()
        harness.isAppActive = true
        harness.autoRide(movingSeconds: 120)
        #expect(try harness.savedRides().count == 1)
        #expect(harness.host.posted.isEmpty)
    }

    @Test func aShortRideIsAnnouncedOnlyIfItIsKept() throws {
        let harness = try Harness()
        harness.autoRide(movingSeconds: 31, gpsKmh: 10.5)
        #expect(harness.recording.pendingShortRide != nil)
        #expect(harness.host.posted.isEmpty)

        harness.recording.resolvePendingShortRide(saving: true)
        #expect(harness.host.posted.count == 1)
    }

    @Test func aDiscardedShortRideIsNotAnnounced() throws {
        let harness = try Harness()
        harness.autoRide(movingSeconds: 31, gpsKmh: 10.5)
        harness.recording.resolvePendingShortRide(saving: false)
        #expect(harness.host.posted.isEmpty)
    }

    @Test func theSwitchStopsNewNotificationsAndRemovesNothing() throws {
        let harness = try Harness()
        harness.recording.startSortie(at: start)
        harness.recording.endRide(saving: true, at: start + 600)
        harness.defaults.set(false, forKey: SettingsKeys.notifiesRideRecorded)
        harness.recording.startSortie(at: start + 700)
        harness.recording.endRide(saving: true, at: start + 1_300)
        #expect(harness.host.posted.count == 1)
        #expect(harness.host.removed.isEmpty)
    }

    @Test func deletingARideRemovesItsNotificationOnceItCannotBeUndone() throws {
        let harness = try Harness()
        harness.recording.startSortie(at: start)
        harness.recording.endRide(saving: true, at: start + 600)
        let ride = try #require(try harness.savedRides().first)
        let identifier = RideNotification.identifier(for: ride.id)

        harness.deletion.delete(ride)
        harness.deletion.undo()
        #expect(harness.host.removed.isEmpty)

        harness.deletion.delete(ride)
        harness.deletion.commit()
        #expect(harness.host.removed == [identifier])
    }

    @Test func aTapHandsOverItsRoute() throws {
        let harness = try Harness()
        let id = UUID()
        harness.host.onOpen?(.ride(id))
        #expect(harness.service.openedRoute == .ride(id))
    }
}

@Suite struct NotificationPermissionTests {
    @Test func readingTheStatusNeverAsks() async throws {
        let harness = try Harness()
        #expect(harness.service.authorization == nil)
        await harness.service.refreshAuthorization()
        #expect(harness.service.authorization == .notDetermined)
        #expect(harness.host.requests == 0)
    }

    @Test func askingStoresTheAnswer() async throws {
        let harness = try Harness()
        harness.host.answer = .denied
        await harness.service.requestAuthorization()
        #expect(harness.service.authorization == .denied)
        #expect(harness.host.requests == 1)
    }

    @Test func theHomeCardShowsOnlyBeforeAnAnswer() {
        #expect(NotificationCard.isShown(authorization: .notDetermined, isDismissed: false, isSwitchedOn: true))
        #expect(!NotificationCard.isShown(authorization: .notDetermined, isDismissed: true, isSwitchedOn: true))
        #expect(!NotificationCard.isShown(authorization: .notDetermined, isDismissed: false, isSwitchedOn: false))
        #expect(!NotificationCard.isShown(authorization: .allowed, isDismissed: false, isSwitchedOn: true))
        #expect(!NotificationCard.isShown(authorization: .denied, isDismissed: false, isSwitchedOn: true))
        #expect(!NotificationCard.isShown(authorization: nil, isDismissed: false, isSwitchedOn: true))
    }

    @Test func settingsStatusIsPlainText() {
        #expect(NotificationSettingsSection.statusText(.allowed) == "Yes")
        #expect(NotificationSettingsSection.statusText(.denied) == "No")
        #expect(NotificationSettingsSection.statusText(.notDetermined) == "Not asked yet")
        #expect(NotificationSettingsSection.statusText(nil) == "—")
    }
}

@Suite struct AppRouteTests {
    @Test(arguments: [AppRoute.ride(UUID()), .document(UUID()), .service])
    func survivesUserInfo(route: AppRoute) {
        #expect(AppRoute(userInfo: route.userInfo) == route)
    }

    @Test func onlyGarageRemindersStayInNotificationCenter() {
        #expect(!AppRoute.ride(UUID()).staysInNotificationCenter)
        #expect(AppRoute.document(UUID()).staysInNotificationCenter)
        #expect(AppRoute.service.staysInNotificationCenter)
    }

    @Test func ignoresWhatItDoesNotKnow() {
        #expect(AppRoute(userInfo: [:]) == nil)
        #expect(AppRoute(userInfo: ["route.kind": "somewhere", "route.id": UUID().uuidString]) == nil)
        #expect(AppRoute(userInfo: ["route.kind": "ride", "route.id": "not-a-uuid"]) == nil)
        #expect(AppRoute(userInfo: ["route.kind": "ride"]) == nil)
        #expect(AppRoute(userInfo: ["route.kind": "document"]) == nil)
    }
}
