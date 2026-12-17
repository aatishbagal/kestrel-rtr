import Foundation
import Testing
@testable import RideActivity

@Suite("RideNotification")
struct RideNotificationTests {
    private let locale = Locale(identifier: "en_GB")

    private func notification(distance: Double, duration: TimeInterval) -> RideNotification {
        RideNotification(rideID: UUID(), name: "Ride · 7:04 PM", distance: distance, duration: duration, locale: locale)
    }

    @Test
    func saysTheNameDistanceAndDuration() {
        let notification = notification(distance: 12_400, duration: 31 * 60)
        #expect(notification.title == "Ride · 7:04 PM recorded")
        #expect(notification.body == "12.4 km in 31 min")
    }

    @Test
    func shortRidesUseMetresAndSeconds() {
        #expect(notification(distance: 140, duration: 45).body.hasPrefix("140 m in 45 sec"))
    }

    @Test
    func longRidesUseHoursAndMinutes() {
        let body = notification(distance: 104_260, duration: 65 * 60).body
        #expect(body.hasPrefix("104.3 km in 1 hr"))
        #expect(body.hasSuffix("5 min"))
    }

    @Test
    func identifierComesFromTheRide() {
        let id = UUID()
        let first = RideNotification(rideID: id, name: "A", distance: 1, duration: 1)
        let second = RideNotification(rideID: id, name: "B", distance: 2, duration: 2)
        #expect(first.identifier == second.identifier)
        #expect(first.identifier == RideNotification.identifier(for: id))
        #expect(RideNotification.identifier(for: UUID()) != first.identifier)
    }
}

@Suite("RideNotificationPolicy")
struct RideNotificationPolicyTests {
    private let id = UUID()

    @Test
    func postsForASavedRideInTheBackground() {
        var policy = RideNotificationPolicy()
        #expect(policy.decide(rideID: id, outcome: .saved, isSwitchedOn: true, isAppActive: false) == .post)
    }

    @Test
    func staysQuietWhileTheAppIsActiveOrTheSwitchIsOff() {
        var policy = RideNotificationPolicy()
        #expect(policy.decide(rideID: id, outcome: .saved, isSwitchedOn: true, isAppActive: true) == .skip(.appActive))
        #expect(policy.decide(rideID: id, outcome: .saved, isSwitchedOn: false, isAppActive: false) == .skip(.switchedOff))
    }

    @Test
    func aShortRideWaitsForTheDecision() {
        var policy = RideNotificationPolicy()
        #expect(policy.decide(rideID: id, outcome: .awaitingDecision, isSwitchedOn: true, isAppActive: false) == .skip(.notSaved))
        #expect(policy.decide(rideID: id, outcome: .saved, isSwitchedOn: true, isAppActive: false) == .post)
    }

    @Test
    func aDiscardedRideIsNeverPosted() {
        var policy = RideNotificationPolicy()
        #expect(policy.decide(rideID: id, outcome: .discarded, isSwitchedOn: true, isAppActive: false) == .skip(.notSaved))
    }

    @Test
    func aSecondSaveDoesNotPostAgain() {
        var policy = RideNotificationPolicy()
        #expect(policy.decide(rideID: id, outcome: .saved, isSwitchedOn: true, isAppActive: false) == .post)
        #expect(policy.decide(rideID: id, outcome: .saved, isSwitchedOn: true, isAppActive: false) == .skip(.alreadyPosted))
        #expect(policy.decide(rideID: UUID(), outcome: .saved, isSwitchedOn: true, isAppActive: false) == .post)
    }

    @Test
    func aDeletedRideIsNeverPosted() {
        var policy = RideNotificationPolicy()
        policy.rideDeleted(id)
        #expect(policy.decide(rideID: id, outcome: .saved, isSwitchedOn: true, isAppActive: false) == .skip(.deleted))
    }
}
