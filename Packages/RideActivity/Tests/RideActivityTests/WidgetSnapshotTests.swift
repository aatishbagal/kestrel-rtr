import Foundation
import Testing
@testable import RideActivity

// Invented places over open water.
private let pier = WidgetSnapshot.Location(name: "Invented Pier, east gate", latitude: 0.5, longitude: -30.5)
private let monday = Date(timeIntervalSince1970: 1_790_553_600)
private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func pins(_ count: Int) -> [WidgetSnapshot.PinnedPlace] {
    (0..<count).map { .init(id: UUID(), name: "Buoy \($0)", latitude: 0.1 * Double($0), longitude: -30) }
}

@Suite("Widget snapshot file")
struct WidgetSnapshotFileTests {
    private func temporaryStore() -> WidgetSnapshotStore {
        WidgetSnapshotStore(directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
    }

    @Test
    func comesBackAsItWasSaved() throws {
        let store = temporaryStore()
        let snapshot = WidgetSnapshot(
            parked: pier, fuelBars: 6, fuelReadAt: monday, odometerKm: 12_480.7, recording: .ride,
            week: .init(start: monday, distance: 48_200, rideCount: 3), pinned: pins(2)
        )
        try store.save(snapshot)
        #expect(store.load() == snapshot)
        #expect(snapshot.odometerKm == 12_480)
    }

    @Test
    func aMissingOrDamagedFileIsNil() {
        #expect(temporaryStore().load() == nil)
        #expect(WidgetSnapshotStore(directory: nil).load() == nil)
        #expect(WidgetSnapshotStore.decode(Data("{}".utf8)) == nil)
        #expect(WidgetSnapshotStore.decode(Data("not json".utf8)) == nil)
    }

    @Test
    func aNewerVersionIsNilAndUnknownFieldsAreIgnored() throws {
        func edited(_ key: String, _ value: Any) throws -> Data {
            let data = try WidgetSnapshotStore.encode(WidgetSnapshot(parked: pier))
            var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            object[key] = value
            return try JSONSerialization.data(withJSONObject: object)
        }
        #expect(try WidgetSnapshotStore.decode(edited("version", WidgetSnapshot.currentVersion + 1)) == nil)
        #expect(try WidgetSnapshotStore.decode(edited("addedLater", 1))?.parked == pier)
    }

    @Test
    func clearingTheParkedSpotRemovesItFromTheFile() throws {
        let store = temporaryStore()
        try store.save(WidgetSnapshot(parked: pier, fuelBars: 3))
        try store.save(WidgetSnapshot(fuelBars: 3))
        let file = try #require(store.directory).appending(path: WidgetSnapshotStore.fileName)
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("Pier"))
    }

    @Test
    func theMapIsKeptForOneSpotAndSizeAndGoesWithIt() throws {
        let store = temporaryStore()
        let key = WidgetMapCache.Key(location: pier, width: 306, height: 96, scale: 3)
        let picture = Data([1, 2, 3])
        try store.save(WidgetSnapshot(parked: pier))
        #expect(store.map.image(for: key) == nil)
        store.map.save(picture, for: key)
        #expect(store.map.image(for: key) == picture)
        #expect(store.map.image(for: .init(location: pier, width: 332, height: 96, scale: 3)) == nil)
        try store.save(WidgetSnapshot(parked: pier, fuelBars: 4))
        #expect(store.map.image(for: key) == picture)
        try store.save(WidgetSnapshot(fuelBars: 4))
        #expect(store.map.image(for: key) == nil)
    }

    @Test(arguments: [0, 9, -1])
    func fuelOutsideTheGaugeIsUnknown(bars: Int) {
        let snapshot = WidgetSnapshot(fuelBars: bars, fuelReadAt: monday)
        #expect(snapshot.fuelBars == nil)
        #expect(snapshot.fuelReadAt == nil)
    }
}

@Suite("Widget snapshot throttle")
struct WidgetSnapshotThrottleTests {
    @Test
    func writesAtMostEveryThirtySeconds() {
        var throttle = WidgetSnapshotThrottle()
        let first = WidgetSnapshot(fuelBars: 6)
        let second = WidgetSnapshot(fuelBars: 5)
        #expect(throttle.decision(for: first, at: monday) == .write)
        throttle.wrote(first, at: monday)
        #expect(throttle.decision(for: second, at: monday + 1) == .wait(until: monday + 30))
        #expect(throttle.decision(for: second, at: monday + 29.9) == .wait(until: monday + 30))
        #expect(throttle.decision(for: second, at: monday + 30) == .write)
    }

    @Test
    func anUnchangedSnapshotIsNeverWritten() {
        var throttle = WidgetSnapshotThrottle(written: WidgetSnapshot(fuelBars: 6, fuelReadAt: monday, odometerKm: 100.1))
        #expect(throttle.decision(for: WidgetSnapshot(fuelBars: 6, fuelReadAt: monday + 60, odometerKm: 100.9), at: monday + 60) == .unchanged)
        let changed = WidgetSnapshot(fuelBars: 6, odometerKm: 101)
        #expect(throttle.decision(for: changed, at: monday + 60) == .write)
        throttle.wrote(changed, at: monday + 60)
        #expect(throttle.decision(for: changed, at: monday + 600) == .unchanged)
    }

    @Test
    func aClockSetBackDoesNotBlockWriting() {
        var throttle = WidgetSnapshotThrottle()
        throttle.wrote(WidgetSnapshot(fuelBars: 6), at: monday)
        #expect(throttle.decision(for: WidgetSnapshot(fuelBars: 5), at: monday - 3600) == .write)
    }

    @Test
    func reloadsOnlyWhatChanged() {
        let idle = WidgetSnapshot(parked: pier, fuelBars: 6, odometerKm: 100)
        #expect(WidgetSurface.affected(from: idle, to: WidgetSnapshot(parked: pier, fuelBars: 6, odometerKm: 101)) == [.home])
        #expect(WidgetSurface.affected(from: idle, to: WidgetSnapshot(parked: pier, fuelBars: 6, odometerKm: 100, pinned: pins(1))) == [.goHomeControl])
        let riding = WidgetSurface.affected(from: idle, to: WidgetSnapshot(parked: pier, fuelBars: 6, odometerKm: 100, recording: .sortie))
        #expect(riding == [.home, .lockParked, .lockSortie, .lockDirections, .lockInline, .sortieControl, .parkedBikeControl])
        #expect(!WidgetSurface.affected(from: nil, to: idle).contains(.pinHereControl))
    }
}

@Suite("Widget week and pins")
struct WidgetWeekAndPinsTests {
    @Test
    func sumsTheRidesSinceMonday() {
        let rides: [(start: Date, distance: Double)] = [
            (monday - 1, 9_000), (monday, 10_000), (monday + 2 * 86_400, 38_200), (monday + 7 * 86_400, 5_000)
        ]
        let week = WidgetSnapshot.Week.summary(of: rides, at: monday + 3 * 86_400, calendar: utc)
        #expect(week == .init(start: monday, distance: 48_200, rideCount: 2))
    }

    @Test
    func lastWeeksTotalIsNotShownThisWeek() {
        let week = WidgetSnapshot.Week(start: monday, distance: 48_200, rideCount: 3)
        #expect(week.current(at: monday + 6 * 86_400, calendar: utc) == week)
        #expect(week.current(at: monday + 7 * 86_400, calendar: utc) == .init(start: monday + 7 * 86_400, distance: 0, rideCount: 0))
    }

    @Test
    func keepsTheFirstEightPins() {
        let many = pins(12)
        #expect(WidgetSnapshot(pinned: many).pinned == Array(many.prefix(8)))
    }

    @Test
    func findsPinsInTheOrderAskedAndSkipsDeletedOnes() {
        let places = pins(3)
        let snapshot = WidgetSnapshot(pinned: places)
        #expect(snapshot.pinnedPlaces(for: [places[2].id, UUID(), places[0].id]) == [places[2], places[0]])
    }

    @Test
    func navigatesToTheChosenPinAndOtherwiseToHome() {
        let home = WidgetSnapshot.PinnedPlace(id: UUID(), name: "home", latitude: 0, longitude: -31)
        let places = pins(2) + [home]
        let snapshot = WidgetSnapshot(pinned: places)
        #expect(snapshot.destination(chosen: places[1].id) == places[1])
        #expect(snapshot.destination(chosen: nil) == home)
        #expect(snapshot.destination(chosen: UUID()) == nil)
        #expect(WidgetSnapshot(pinned: pins(2)).destination(chosen: nil) == nil)
    }
}

@Suite("Widget states")
struct WidgetContentTests {
    @Test
    func choosesTheStateFromTheSnapshot() {
        #expect(WidgetContent(nil).status == .noBike)
        #expect(WidgetContent(WidgetSnapshot(pinned: pins(1))).status == .noBike)
        #expect(WidgetContent(WidgetSnapshot(odometerKm: 10)).status == .noParkedSpot)
        #expect(WidgetContent(WidgetSnapshot(parked: pier)).status == .parked)
        #expect(WidgetContent(WidgetSnapshot(parked: pier, recording: .ride)).status == .recordingRide)
        #expect(WidgetContent(WidgetSnapshot(recording: .sortie)).status == .recordingSortie)
    }

    @Test
    func onlyASortieOffersEndAndOnlyAParkedBikeOffersDirections() {
        let parked = WidgetContent(WidgetSnapshot(parked: pier))
        let ride = WidgetContent(WidgetSnapshot(parked: pier, recording: .ride))
        let sortie = WidgetContent(WidgetSnapshot(parked: pier, recording: .sortie))
        #expect([parked, ride, sortie].map(\.endsRecording) == [false, false, true])
        #expect([parked, ride, sortie].map(\.canWalkToBike) == [true, false, false])
        #expect(ride.place == "From Invented Pier, east gate")
        #expect(ride.mapNote == "Map returns when you park.")
    }

    @Test
    func unknownFuelIsADashNeverZero() {
        let content = WidgetContent(WidgetSnapshot(parked: pier))
        #expect(content.fuelCaption == "Fuel —")
        #expect(content.fuelFraction == "—")
        #expect(content.odometer() == "—")
        #expect(content.inline == "Invented Pier · fuel —")
        #expect(WidgetContent(WidgetSnapshot(fuelBars: 1)).inline == "Fuel 1/8")
    }

    @Test(arguments: [
        ("Invented Pier, east gate", "Invented Pier"),
        ("Invented Avenue North", "Invented"),
        ("Fourteen Chars", "Fourteen Chars"),
        ("Unbreakablelongname", "Unbreakablelon")
    ])
    func shortensPlacesForTheInlineWidget(name: String, short: String) {
        #expect(WidgetContent.shortPlace(name) == short)
    }

    @Test
    func controlsFollowTheSnapshot() {
        let home = WidgetSnapshot.PinnedPlace(id: UUID(), name: "Home", latitude: 0, longitude: -31)
        #expect(WidgetControlContent.goHome(nil, chosen: nil).title == "Set Home")
        #expect(WidgetControlContent.goHome(WidgetSnapshot(pinned: [home]), chosen: nil).title == "Go Home")
        #expect(WidgetControlContent.sortie(nil) == WidgetControlContent(title: "Sortie", value: "Start"))
        #expect(WidgetControlContent.sortie(WidgetSnapshot(recording: .ride)) == WidgetControlContent(title: "Sortie", value: "Ride on"))
        #expect(WidgetControlContent.sortie(WidgetSnapshot(recording: .sortie)) == WidgetControlContent(title: "Recording", value: "Tap to end", isOn: true))
        #expect(WidgetControlContent.parkedBike(nil).value == "No spot yet")
        #expect(WidgetControlContent.parkedBike(WidgetSnapshot(parked: pier)).value == "Directions")
        #expect(WidgetControlContent.parkedBike(WidgetSnapshot(parked: pier, recording: .ride)).value == "Riding now")
    }
}

@MainActor
@Suite("Widget actions")
struct WidgetActionTests {
    private final class FakeHandler: WidgetActionHandling {
        var calls: [String] = []
        func startSortie() throws(WidgetActionError) { calls.append("start") }
        func endRide() { calls.append("end") }
        func openWalkingDirections() {}
        func openNavigation(to placeID: UUID?) {}
        func pinCurrentLocation() async throws(WidgetActionError) -> String { "" }
        func showLocationProblem() {}
    }

    @Test
    func theToggleStartsWhenOnAndEndsWhenOff() throws {
        let registry = WidgetActionRegistry()
        let handler = FakeHandler()
        #expect(throws: WidgetActionError.appNotReady) { try registry.setSortieRecording(true) }
        registry.handler = handler
        try registry.setSortieRecording(true)
        try registry.setSortieRecording(false)
        #expect(handler.calls == ["start", "end"])
    }
}

@Suite("Widget action links")
struct WidgetActionLinkTests {
    @Test(arguments: WidgetActionLink.allCases)
    func readsBackItsOwnLinks(link: WidgetActionLink) throws {
        #expect(WidgetActionLink(try #require(link.url)) == link)
    }

    @Test(arguments: ["kestrel://ride/start-sortie", "https://widget/start-sortie", "kestrel://widget/other", "kestrel://widget"])
    func ignoresOtherLinks(link: String) throws {
        #expect(WidgetActionLink(try #require(URL(string: link))) == nil)
    }
}
