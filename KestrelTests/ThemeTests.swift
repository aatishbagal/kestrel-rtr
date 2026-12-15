import FuelKit
import Foundation
import RideActivity
import SwiftData
import SwiftUI
import Testing
@testable import Kestrel

private func freshDefaults() throws -> UserDefaults {
    try #require(UserDefaults(suiteName: "ThemeTests.\(UUID().uuidString)"))
}

@MainActor
@Suite struct ThemeStoreTests {
    @Test func startsRedAndKeepsTheChoice() throws {
        let defaults = try freshDefaults()
        let shared = try freshDefaults()
        let store = ThemeStore(defaults: defaults, shared: shared, switchesInstantly: { false })
        var changes = 0
        store.onChange = { changes += 1 }
        #expect(store.theme == .red)
        #expect(store.glow.slateAmount == 0)

        store.toggle()
        #expect(store.theme == .slate)
        #expect(store.glow.slateAmount == 1)
        #expect(store.glow.animation != nil)
        #expect(SharedTheme.load(from: shared) == .slate)
        #expect(changes == 1)

        let relaunched = ThemeStore(defaults: defaults, shared: shared)
        #expect(relaunched.theme == .slate)
        #expect(relaunched.glow == ThemeGlow(theme: .slate))
        relaunched.toggle()
        #expect(ThemeStore.stored(in: defaults) == .red)
        #expect(SharedTheme.load(from: shared) == .red)
    }

    @Test func switchesAtOnceWithReduceMotionOrLowPower() throws {
        let store = ThemeStore(defaults: try freshDefaults(), shared: nil, switchesInstantly: { true })
        store.toggle()
        #expect(store.glow == ThemeGlow(theme: .slate, animation: nil))
    }
}

@MainActor
@Suite struct ThemeGlowColourTests {
    private func resolved(_ color: Color) -> Color.Resolved {
        var environment = EnvironmentValues()
        environment.colorScheme = .dark
        return color.resolve(in: environment)
    }

    private func isClose(_ a: Color, _ b: Color, within tolerance: Float = 0.002) -> Bool {
        let a = resolved(a)
        let b = resolved(b)
        return abs(a.red - b.red) < tolerance && abs(a.green - b.green) < tolerance && abs(a.blue - b.blue) < tolerance && abs(a.opacity - b.opacity) < tolerance
    }

    @Test func theRedThemeIsExactlyKestrelRed() {
        #expect(resolved(.kestrelGlow(.red)) == resolved(.kestrelRed))
        #expect(resolved(.kestrelGlow(slateAmount: 0)) == resolved(.kestrelRed))
    }

    @Test func slateIsSlateTopLiftedTowardBone() {
        let expected = Color.slateTop.mix(with: .bone, by: ThemeGlow.slateLift, in: .perceptual)
        #expect(resolved(.kestrelGlow(.slate)) == resolved(expected))
        let slate = resolved(.kestrelGlow(.slate))
        #expect(slate.blue > slate.red)
    }

    @Test func theMidpointLiesHalfwayAndTheEndsDoNotJump() {
        let red = Color.kestrelGlow(.red)
        let slate = Color.kestrelGlow(.slate)
        #expect(isClose(.kestrelGlow(slateAmount: 0.5), red.mix(with: slate, by: 0.5, in: .perceptual)))
        #expect(isClose(.kestrelGlow(slateAmount: 0.001), red, within: 0.01))
        #expect(isClose(.kestrelGlow(slateAmount: 0.999), slate, within: 0.01))
    }

    // No flash on the way: each channel only ever moves from its red value to its slate value.
    @Test func everyChannelMovesOneWay() {
        let steps = stride(from: 0.0, through: 1, by: 0.05).map { resolved(.kestrelGlow(slateAmount: $0)) }
        for (from, to) in zip(steps, steps.dropFirst()) {
            #expect(to.red <= from.red + 0.001)
            #expect(to.green >= from.green - 0.001)
            #expect(to.blue >= from.blue - 0.001)
        }
    }
}

@Suite struct PullLatchTests {
    private let markEnd = PullReveal.distance
    private let barEnd = PullReveal.distance + PullReveal.barDistance

    // Sizes read from an iPhone with safe areas of 47 and 83 points.
    @Test func thePullStartsAtTheEndOfTheContent() {
        func overscroll(_ offset: CGFloat, contentHeight: CGFloat = 1_102) -> CGFloat {
            PullReveal.overscroll(offset: offset, contentHeight: contentHeight, topInset: 47, bottomInset: 83, fullHeight: 844)
        }
        #expect(overscroll(300) == 0)
        #expect(overscroll(341) == 0)
        #expect(overscroll(341 + 96) == 96)
        #expect(overscroll(-47, contentHeight: 200) == 0)
        #expect(overscroll(-27, contentHeight: 200) == 20)
    }

    @Test func theMarkOpensFirstAndThenTheBarFills() {
        #expect(PullProgress(overscroll: -20) == PullProgress(overscroll: 0))
        #expect(PullProgress(overscroll: markEnd / 2).mark == 0.5)
        #expect(PullProgress(overscroll: markEnd / 2).bar == 0)
        #expect(PullProgress(overscroll: markEnd).mark == 1)
        #expect(PullProgress(overscroll: markEnd).bar == 0)
        #expect(abs(PullProgress(overscroll: (markEnd + barEnd) / 2).bar - 0.5) < 0.001)
        #expect(PullProgress(overscroll: barEnd + 50).mark == 1)
        #expect(PullProgress(overscroll: barEnd + 50).bar == 1)
    }

    @Test func fillsOnceUntilTheFingerLiftsAndTheContentReturns() {
        var latch = PullLatch()
        func pull(_ overscroll: CGFloat, isDragging: Bool) -> Bool {
            latch.update(overscroll: overscroll, isDragging: isDragging)
        }
        #expect(!pull(barEnd - 1, isDragging: true))
        #expect(pull(barEnd, isDragging: true))
        #expect(!pull(barEnd + 10, isDragging: true))
        // Back to the start and down again without lifting.
        #expect(!pull(0, isDragging: true))
        #expect(!pull(barEnd, isDragging: true))
        #expect(latch.bar(PullProgress(overscroll: markEnd)) == 1)
        // Lifted, then caught again before the content is back at rest.
        #expect(!pull(barEnd, isDragging: false))
        #expect(!pull(barEnd, isDragging: true))
        #expect(latch.bar(PullProgress(overscroll: barEnd)) == 0)
        #expect(!pull(20, isDragging: false))
        #expect(latch.phase == .returning)
        #expect(!pull(0.3, isDragging: false))
        #expect(latch.phase == .armed)
        #expect(pull(barEnd, isDragging: true))
    }

    @Test func lettingGoEarlyOrAFlingDoesNothing() {
        var latch = PullLatch()
        func pull(_ overscroll: CGFloat, isDragging: Bool) -> Bool {
            latch.update(overscroll: overscroll, isDragging: isDragging)
        }
        #expect(!pull(barEnd - 1, isDragging: true))
        #expect(!pull(barEnd - 1, isDragging: false))
        #expect(!pull(barEnd + 40, isDragging: false))
        #expect(latch.phase == .armed)
    }
}

@Suite struct HomeFuelSummaryTests {
    private let day: TimeInterval = 86_400
    private let start = Date(timeIntervalSince1970: 1_900_000_000)

    private func fill(_ days: Double, km: Double, litres: Double) -> FuelFillRecord {
        FuelFillRecord(date: start.addingTimeInterval(days * day), litres: litres, odometerKm: km)
    }

    @Test func showsTheFuelLogsOwnNumbers() {
        let fills = [fill(0, km: 1_000, litres: 10), fill(5, km: 1_400, litres: 10)]
        let estimate = FuelRangeEstimate.estimate(
            fills: fills,
            odometer: OdometerReading(km: 1_500, readAt: start.addingTimeInterval(6 * day)),
            rides: [],
            tankCapacityLitres: 12
        )
        let summary = HomeFuelSummary(estimate: estimate, kmPerLitre: FuelStatistics(fills: fills).overallKmPerLitre)
        #expect(summary.range == 380.formatted())
        #expect(summary.efficiency == FuelText.economy(40))
        #expect(summary.rangeNote == "Estimate, not a bike reading")
        #expect(summary.efficiencyNote == nil)
        #expect(summary.spokenRange == "Range, \(380.formatted()) kilometres. Estimate, not a bike reading.")
        #expect(summary.spokenEfficiency == "Efficiency, \(FuelText.economy(40)) kilometres per litre.")
    }

    @Test func saysWhatToAddWithoutEnoughHistory() {
        let summary = HomeFuelSummary(estimate: nil, kmPerLitre: nil)
        #expect(summary.range == "—")
        #expect(summary.efficiency == "—")
        #expect(summary.rangeNote == "Add fill-ups in Garage")
        #expect(summary.efficiencyNote == "Add fill-ups in Garage")
        #expect(summary.spokenRange == "Range, not available. Add fill-ups in Garage.")
        #expect(summary.spokenEfficiency == "Efficiency, not available. Add fill-ups in Garage.")
    }
}
