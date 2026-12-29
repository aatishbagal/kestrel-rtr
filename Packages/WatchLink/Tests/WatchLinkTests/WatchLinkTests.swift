import Foundation
import RideActivity
import Testing
@testable import WatchLink

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func roundTrip(_ message: WatchMessage) throws -> WatchMessage? {
    WatchMessage(dictionary: try message.dictionary())
}

private func stateDictionary(_ json: String) -> [String: Any] {
    [WatchMessage.kindKey: "state", WatchMessage.payloadKey: Data(json.utf8)]
}

@Suite("Messages")
struct WatchMessageTests {
    @Test func everySampleRoundTrips() throws {
        for sample in WatchStateSamples.all(relativeTo: now) {
            let decoded = try roundTrip(.state(sample.state))
            #expect(decoded == .state(sample.state), "\(sample.id)")
        }
    }

    @Test func cuesAndCommandsRoundTrip() throws {
        for cue in WatchCue.allCases {
            let message = WatchCueMessage(cue: cue, sentAt: now, cause: cue == .disconnected ? "Disconnected by the bike" : nil)
            #expect(try roundTrip(.cue(message)) == .cue(message))
        }
        let test = WatchCueMessage(cue: .turnNow(.left), sentAt: now, isTest: true)
        #expect(try roundTrip(.cue(test)) == .cue(test))
        let command = WatchCommandMessage(command: .repeatInstruction, sentAt: now)
        #expect(try roundTrip(.command(command)) == .command(command))
    }

    @Test func everyStateFitsTheSizeBudget() throws {
        let long = String(repeating: "Very Long Street Name ", count: 20)
        var states = WatchStateSamples.all(relativeTo: now).map(\.state)
        states.append(WatchState(
            sequence: Int.max,
            sentAt: now,
            mode: .navigating,
            bike: .connecting,
            speedKmh: 199,
            gear: 6,
            rpm: 11_999,
            rideStart: now,
            navigation: WatchState.Navigation(
                arrow: .sharpLeft,
                maneuverID: 999,
                distanceToManeuver: 123_456.789,
                street: long,
                instruction: "In 1.5 kilometres, turn sharp left onto \(long)",
                arrival: now,
                remainingDistance: 987_654.321,
                status: .rerouteFailed
            )
        ))
        for state in states {
            let size = try WatchMessage.state(state).payload().count
            #expect(size <= WatchState.encodedSizeBudget, "\(size) bytes")
        }
    }

    @Test func longTextIsClipped() {
        let long = String(repeating: "Street ", count: 50)
        let navigation = WatchState.Navigation(
            arrow: .left, maneuverID: 1, distanceToManeuver: 10, street: long, instruction: long,
            arrival: now, remainingDistance: 10, status: .onRoute
        )
        #expect(navigation.street?.count == WatchState.maxStreetLength)
        #expect(navigation.instruction?.count == WatchState.maxInstructionLength)
    }
}

@Suite("Versioning and unknown values")
struct WatchToleranceTests {
    @Test func unknownModeBikeAndStatusFallBack() throws {
        let json = """
        {"version":7,"sequence":4,"sentAt":1800000000,"mode":"hovering","bike":"teleporting","futureField":true,
         "navigation":{"arrow":"spiral","maneuverID":2,"distanceToManeuver":120,"arrival":1800000600,"remainingDistance":900,"status":"sideways"}}
        """
        guard case .state(let state) = WatchMessage(dictionary: stateDictionary(json)) else {
            Issue.record("A newer state should still decode")
            return
        }
        #expect(state.version == 7)
        #expect(state.mode == .idle)
        #expect(state.bike == .disconnected)
        #expect(state.navigation?.arrow == nil)
        #expect(state.navigation?.status == .onRoute)
        #expect(state.cuesEnabled)
    }

    @Test func aBrokenNavigationBlockIsDroppedNotTheState() {
        let json = #"{"version":1,"mode":"navigating","navigation":{"arrow":"left"}}"#
        guard case .state(let state) = WatchMessage(dictionary: stateDictionary(json)) else {
            Issue.record("The state should decode without its navigation")
            return
        }
        #expect(state.mode == .navigating)
        #expect(state.navigation == nil)
    }

    @Test func unknownKindsAndCuesAreIgnored() {
        #expect(WatchMessage(dictionary: [WatchMessage.kindKey: "telepathy", WatchMessage.payloadKey: Data("{}".utf8)]) == nil)
        #expect(WatchMessage(dictionary: [WatchMessage.kindKey: "state"]) == nil)
        let cue = #"{"version":1,"kind":"sneeze","sentAt":1800000000}"#
        #expect(WatchMessage(dictionary: [WatchMessage.kindKey: "cue", WatchMessage.payloadKey: Data(cue.utf8)]) == nil)
        let command = #"{"version":1,"command":"selfDestruct","sentAt":1800000000}"#
        #expect(WatchMessage(dictionary: [WatchMessage.kindKey: "command", WatchMessage.payloadKey: Data(command.utf8)]) == nil)
    }

    @Test func anUnknownCueDirectionIsNeutral() {
        let cue = #"{"version":2,"kind":"turnNow","direction":"up","sentAt":1800000000}"#
        let message = WatchMessage(dictionary: [WatchMessage.kindKey: "cue", WatchMessage.payloadKey: Data(cue.utf8)])
        #expect(message == .cue(WatchCueMessage(cue: .turnNow(.neutral), sentAt: now, version: 2)))
    }

    @Test func missingVersionIsRejected() {
        #expect(WatchMessage(dictionary: stateDictionary(#"{"mode":"riding"}"#)) == nil)
    }
}

@Suite("Cues")
struct WatchCueTests {
    @Test func directionComesFromTheArrowFamily() {
        for arrow in [RideActivityArrow.slightLeft, .left, .sharpLeft] {
            #expect(WatchCue.Direction(arrow: arrow) == .left)
        }
        for arrow in [RideActivityArrow.slightRight, .right, .sharpRight] {
            #expect(WatchCue.Direction(arrow: arrow) == .right)
        }
        for arrow in [RideActivityArrow.straight, .uTurn, .arrive, .roundabout] {
            #expect(WatchCue.Direction(arrow: arrow) == .neutral)
        }
        #expect(WatchCue.Direction(arrow: nil) == .neutral)
    }

    @Test func staleCuesAreDetected() {
        let message = WatchCueMessage(cue: .arrived, sentAt: now)
        #expect(!message.isStale(at: now.addingTimeInterval(WatchCueMessage.maxAge)))
        #expect(message.isStale(at: now.addingTimeInterval(WatchCueMessage.maxAge + 0.1)))
        #expect(message.isStale(at: now.addingTimeInterval(-WatchCueMessage.maxAge - 0.1)))
    }
}

@Suite("Haptic patterns")
struct WatchHapticPatternTests {
    @Test func everyCueHasItsOwnPattern() {
        let patterns = WatchCue.allCases.map(\.hapticPattern)
        #expect(Set(patterns).count == WatchCue.allCases.count)
    }

    @Test func leftAndRightDifferInTypeAndCount() {
        for make in [WatchCue.approachingTurn, WatchCue.turnNow] {
            let left = make(.left).hapticPattern
            let right = make(.right).hapticPattern
            #expect(left.tone != right.tone)
            #expect(left.count != right.count)
        }
    }

    @Test func approachingAndNowDiffer() {
        for direction in WatchCue.Direction.allCases {
            #expect(WatchCue.approachingTurn(direction).hapticPattern != WatchCue.turnNow(direction).hapticPattern)
        }
    }

    @Test func patternsAreShortAndFinite() {
        for cue in WatchCue.allCases {
            let pattern = cue.hapticPattern
            #expect(pattern.count >= 1)
            #expect(pattern.tones.count == pattern.count)
            #expect(pattern.duration <= 2)
        }
    }
}

@Suite("Pages")
struct WatchPresentationTests {
    private let locale = Locale(identifier: "en_GB")

    private func sample(_ id: String) -> WatchState {
        WatchStateSamples.all(relativeTo: now).first { $0.id == id }!.state
    }

    @Test func ridingWithoutADestinationShowsNoRoute() {
        let content = WatchPresentation.navigation(sample("riding"), locale: locale)
        #expect(content.status == WatchPresentation.noRoute)
        #expect(content.arrowSymbol == nil)
        #expect(!content.canRepeat)
    }

    @Test func navigatingShowsArrowDistanceStreetAndArrival() {
        let content = WatchPresentation.navigation(sample("approaching"), locale: locale)
        #expect(content.arrowSymbol == RideActivityArrow.left.symbolName)
        #expect(content.distance == "300 m")
        #expect(content.street == WatchStateSamples.street)
        #expect(content.status == nil)
        #expect(content.arrivalLine?.hasSuffix("8.1 km left") == true)
        #expect(content.accessibilityLabel == "In 300 metres, turn left onto \(WatchStateSamples.street).")
        #expect(content.canRepeat)
    }

    @Test func offRouteReroutingAndArrivedShowPlainText() {
        let offRoute = WatchPresentation.navigation(sample("offRoute"), locale: locale)
        #expect(offRoute.status == "Off route")
        #expect(offRoute.arrowSymbol == nil)
        #expect(offRoute.distance == nil)
        #expect(!offRoute.canRepeat)
        #expect(WatchPresentation.navigation(sample("rerouting"), locale: locale).status == "Rerouting")
        let arrived = WatchPresentation.navigation(sample("arrived"), locale: locale)
        #expect(arrived.status == "Arrived")
        #expect(arrived.arrowSymbol == RideActivityArrow.arrive.symbolName)
        #expect(arrived.arrivalLine == nil)
    }

    @Test func unknownGearAndAbsentRPMShowADash() {
        let content = WatchPresentation.bike(sample("ridingUnknownGear"), locale: locale)
        #expect(content.speed == "32")
        #expect(content.gear == RideActivityFormatting.unknown)
        #expect(content.rpm == nil)
        #expect(content.connection == "Connected")
        #expect(content.accessibilityLabel == "Speed 32 kilometres per hour. Gear unknown. RPM unknown. Bike connected.")
    }

    @Test func gearNeutralAndRPM() {
        #expect(WatchPresentation.bike(sample("riding"), locale: locale).gear == "5")
        #expect(WatchPresentation.bike(sample("riding"), locale: locale).rpm == 7_400)
        #expect(WatchPresentation.bike(sample("ridingNeutral"), locale: locale).gear == "N")
    }

    @Test func aDisconnectedBikeShowsNoLiveValues() {
        let content = WatchPresentation.bike(sample("disconnected"), locale: locale)
        #expect(content.connection == "Disconnected")
        #expect(content.speed == RideActivityFormatting.unknown)
        #expect(content.rpm == nil)
    }

    @Test func idleAndEnded() {
        #expect(WatchPresentation.idle(sample("idle")).title == WatchPresentation.waitingTitle)
        #expect(WatchPresentation.idle(sample("ended")).title == WatchPresentation.endedTitle)
    }

    @Test func rpmIsCappedToTheGauge() {
        var state = sample("riding")
        state.rpm = 20_000
        #expect(WatchPresentation.bike(state, locale: locale).rpm == WatchPresentation.rpmGaugeMaximum)
    }
}

@Suite("State changes")
struct WatchStateChangeTests {
    @Test func liveValuesAreNotContextChanges() {
        let base = WatchStateSamples.arrow(.left, distance: 400, relativeTo: now)
        var live = base
        live.speedKmh = 70
        live.rpm = 9_000
        live.navigation?.distanceToManeuver = 380
        live.sequence += 1
        #expect(!live.differsInContext(from: base))
        #expect(live.differsInDisplay(from: base))
    }

    @Test func modeConnectionAndManeuverAreContextChanges() {
        let base = WatchStateSamples.arrow(.left, distance: 400, relativeTo: now)
        var mode = base
        mode.mode = .riding
        var bike = base
        bike.bike = .disconnected
        var maneuver = base
        maneuver.navigation?.maneuverID += 1
        var status = base
        status.navigation?.status = .offRoute
        for changed in [mode, bike, maneuver, status] {
            #expect(changed.differsInContext(from: base))
        }
    }

    @Test func onlyTheSequenceAndTimeAreNotADisplayChange() {
        let base = WatchStateSamples.arrow(.left, distance: 400, relativeTo: now)
        var later = base
        later.sequence = 99
        later.sentAt = now.addingTimeInterval(5)
        #expect(!later.differsInDisplay(from: base))
    }
}

@Suite("Watch rules")
struct WatchRuleTests {
    private let riding = WatchState(sequence: 1, sentAt: now, mode: .riding, bike: .connected)

    @Test func olderStatesAreIgnored() {
        var later = riding
        later.sentAt = now.addingTimeInterval(1)
        #expect(later.isNewer(than: riding))
        #expect(!riding.isNewer(than: later))
        var sameTime = riding
        sameTime.sequence = 2
        #expect(sameTime.isNewer(than: riding))
        #expect(riding.isNewer(than: WatchState.idle))
    }

    @Test func rideCuesNeedARideTheWorkoutAndTheSetting() {
        let cue = WatchCueMessage(cue: .turnNow(.left), sentAt: now)
        #expect(WatchCuePolicy.shouldPlay(cue, state: riding, isWorkoutRunning: true, at: now))
        #expect(!WatchCuePolicy.shouldPlay(cue, state: riding, isWorkoutRunning: false, at: now))
        #expect(!WatchCuePolicy.shouldPlay(cue, state: WatchState(sentAt: now, mode: .idle), isWorkoutRunning: true, at: now))
        var off = riding
        off.cuesEnabled = false
        #expect(!WatchCuePolicy.shouldPlay(cue, state: off, isWorkoutRunning: true, at: now))
    }

    @Test func aThemeFromAnOlderOrNewerPhoneReadsAsRed() throws {
        func decoded(_ theme: String) throws -> WatchState {
            try JSONDecoder().decode(WatchState.self, from: Data(#"{"version":1,"mode":"idle"\#(theme)}"#.utf8))
        }
        #expect(try decoded("").theme == .red)
        #expect(try decoded(#","theme":"slate""#).theme == .slate)
        #expect(try decoded(#","theme":"addedLater""#).theme == .red)
        var slate = riding
        slate.theme = .slate
        #expect(slate.differsInContext(from: riding))
    }

    @Test func aTypefaceFromAnOlderOrNewerPhoneReadsAsTheDefault() throws {
        func decoded(_ typeface: String) throws -> WatchState {
            try JSONDecoder().decode(WatchState.self, from: Data(#"{"version":1,"mode":"idle"\#(typeface)}"#.utf8))
        }
        #expect(try decoded("").typeface == .system)
        #expect(try decoded(#","typeface":"panchang""#).typeface == .panchang)
        #expect(try decoded(#","typeface":"addedLater""#).typeface == .system)
        var panchang = riding
        panchang.typeface = .panchang
        #expect(panchang.differsInContext(from: riding))
    }

    @Test func staleCuesNeverPlay() {
        let cue = WatchCueMessage(cue: .turnNow(.right), sentAt: now)
        let test = WatchCueMessage(cue: .turnNow(.right), sentAt: now, isTest: true)
        let late = now.addingTimeInterval(WatchCueMessage.maxAge + 1)
        #expect(!WatchCuePolicy.shouldPlay(cue, state: riding, isWorkoutRunning: true, at: late))
        #expect(!WatchCuePolicy.shouldPlay(test, state: riding, isWorkoutRunning: true, at: late))
    }

    @Test func testCuesPlayWithoutARide() {
        let test = WatchCueMessage(cue: .disconnected, sentAt: now, isTest: true)
        #expect(WatchCuePolicy.shouldPlay(test, state: .idle, isWorkoutRunning: false, at: now))
    }
}
