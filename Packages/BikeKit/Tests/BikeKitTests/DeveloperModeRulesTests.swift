import Foundation
import Testing
@testable import BikeKit

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

@Suite struct DeveloperModeTapCounterTests {
    @Test func theSeventhTapInARowTurnsDeveloperModeOn() {
        var counter = DeveloperModeTapCounter()
        for tap in 1..<DeveloperModeTapCounter.requiredTaps {
            #expect(counter.tap(at: start.addingTimeInterval(Double(tap) * 0.4), isOn: false) == .counting(remaining: 7 - tap))
        }
        #expect(counter.tap(at: start.addingTimeInterval(3), isOn: false) == .turnedOn)
        #expect(counter.count == 0)
    }

    @Test func aLongPauseStartsTheCountAgain() {
        var counter = DeveloperModeTapCounter()
        for tap in 0..<6 {
            _ = counter.tap(at: start.addingTimeInterval(Double(tap) * 0.4), isOn: false)
        }
        let afterPause = start.addingTimeInterval(2 + DeveloperModeTapCounter.resetInterval + 1)
        #expect(counter.tap(at: afterPause, isOn: false) == .counting(remaining: 6))
    }

    @Test func tapsWhileOnOnlySayItIsAlreadyOn() {
        var counter = DeveloperModeTapCounter()
        _ = counter.tap(at: start, isOn: false)
        #expect(counter.tap(at: start.addingTimeInterval(0.5), isOn: true) == .alreadyOn)
        #expect(counter.count == 0)
    }

    @Test func sixTapsAreNotEnough() {
        var counter = DeveloperModeTapCounter()
        let results = (0..<6).map { counter.tap(at: start.addingTimeInterval(Double($0) * 0.3), isOn: false) }
        #expect(!results.contains(.turnedOn))
    }
}

@Suite struct BikeSourceRuleTests {
    @Test func withoutDeveloperModeTheSourceIsAlwaysTheRealBike() {
        #expect(BikeSourceRule.effective(stored: nil, isDeveloperModeOn: false) == .real)
        #expect(BikeSourceRule.effective(stored: .mock, isDeveloperModeOn: false) == .real)
        #expect(BikeSourceRule.effective(stored: .real, isDeveloperModeOn: false) == .real)
    }

    @Test func developerModeKeepsTheStoredChoiceAndDefaultsToTheRealBike() {
        #expect(BikeSourceRule.effective(stored: .mock, isDeveloperModeOn: true) == .mock)
        #expect(BikeSourceRule.effective(stored: .real, isDeveloperModeOn: true) == .real)
        #expect(BikeSourceRule.effective(stored: nil, isDeveloperModeOn: true) == .real)
    }

    @Test func automaticSwitchesToDemoDataNeedDeveloperMode() {
        #expect(!BikeSourceRule.allowsAutomaticSwitch(to: .mock, isDeveloperModeOn: false))
        #expect(BikeSourceRule.allowsAutomaticSwitch(to: .real, isDeveloperModeOn: false))
        #expect(BikeSourceRule.allowsAutomaticSwitch(to: .mock, isDeveloperModeOn: true))
    }
}
