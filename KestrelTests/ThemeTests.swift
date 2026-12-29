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

    @Test func startsWithSFProAndKeepsTheChosenTypeface() throws {
        let defaults = try freshDefaults()
        let shared = try freshDefaults()
        let store = ThemeStore(defaults: defaults, shared: shared)
        var changes = 0
        store.onTypefaceChange = { changes += 1 }
        #expect(store.typeface == .system)

        store.select(.panchang)
        store.select(.panchang)
        #expect(changes == 1)
        #expect(SharedTypeface.load(from: shared) == .panchang)
        #expect(ThemeStore(defaults: defaults, shared: shared).typeface == .panchang)
        #expect(store.theme == .red)
    }

    @Test func theDisplayFontFollowsTheTypeface() {
        let current = CurrentTypeface()
        #expect(current.value == .system)
        current.typeface = .panchang
        #expect(current.value == .panchang)
        current.source = { .system }
        #expect(current.value == .system)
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
    private let open = PullReveal.distance

    @Test func opensOnceUntilTheFingerLiftsAndTheContentReturns() {
        var latch = PullLatch()
        func pull(_ overscroll: CGFloat, isDragging: Bool) -> Bool {
            latch.update(overscroll: overscroll, isDragging: isDragging)
        }
        #expect(!pull(open - 1, isDragging: true))
        #expect(pull(open, isDragging: true))
        #expect(!pull(open + 10, isDragging: true))
        // Back to the start and down again without lifting.
        #expect(!pull(0, isDragging: true))
        #expect(!pull(open, isDragging: true))
        // Lifted, then caught again before the content is back.
        #expect(!pull(open, isDragging: false))
        #expect(!pull(open, isDragging: true))
        #expect(!latch.isArmed)
        #expect(!pull(0, isDragging: false))
        #expect(latch.isArmed)
        #expect(pull(open, isDragging: true))
    }

    @Test func lettingGoEarlyOrAFlingDoesNothing() {
        var latch = PullLatch()
        func pull(_ overscroll: CGFloat, isDragging: Bool) -> Bool {
            latch.update(overscroll: overscroll, isDragging: isDragging)
        }
        #expect(!pull(open - 1, isDragging: true))
        #expect(!pull(open - 1, isDragging: false))
        #expect(!pull(open + 40, isDragging: false))
        #expect(latch.isArmed)
    }

    // The theme switches with the hard tap, so both must come at the same distance.
    @MainActor
    @Test func theLastTapComesWhenTheLatchFires() {
        let last = PullReveal.hapticSteps
        #expect(PullReveal.feedback(from: last - 1, to: last) == .impact(flexibility: .rigid, intensity: 0.8))
        #expect(PullReveal.feedback(from: last, to: last - 1) == nil)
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
