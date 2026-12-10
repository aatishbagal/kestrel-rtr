import BikeKit
import Foundation
import Testing
@testable import Kestrel

@Suite struct FuelGaugeTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func live(_ bars: Int?) -> FuelReading {
        FuelReading(bars: bars, readAt: now, source: .live)
    }

    private func lastKnown(_ bars: Int?, readAt: Date?) -> FuelReading {
        FuelReading(bars: bars, readAt: readAt, source: .lastKnown)
    }

    private func elapsed(_ seconds: Double, width: Duration.UnitsFormatStyle.UnitWidth) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: width, maximumUnitCount: 1))
    }

    @Test(arguments: Array(BikeTelemetry.fuelBarRange))
    func barsLightThatManySegmentsFromTheLeft(bars: Int) {
        #expect(live(bars).litCount == bars)
    }

    @Test(arguments: [nil, 0, 9, 255] as [Int?])
    func unknownAndOutOfRangeLightNothingAndShowNoCaption(bars: Int?) {
        let reading = live(bars)
        #expect(reading.litCount == nil)
        #expect(reading.caption(now: now) == nil)
        #expect(reading.spoken(now: now) == "Fuel, not available")
    }

    @Test func liveFuelIsReadAtStart() {
        #expect(live(7).caption(now: now.addingTimeInterval(3_600)) == "Read at start")
        #expect(live(7).spoken(now: now) == "Fuel, 7 of 8 bars, read when the bike connected")
    }

    @Test func lastKnownFuelGivesItsAge() {
        let reading = lastKnown(2, readAt: now.addingTimeInterval(-7_200))
        #expect(reading.caption(now: now) == "As of \(elapsed(7_200, width: .abbreviated)) ago")
        #expect(reading.spoken(now: now) == "Fuel, 2 of 8 bars, as of \(elapsed(7_200, width: .wide)) ago")
    }

    @Test func lastKnownFuelUnderAMinuteIsJustNow() {
        let reading = lastKnown(1, readAt: now.addingTimeInterval(-20))
        #expect(reading.caption(now: now) == "As of just now")
        #expect(reading.spoken(now: now) == "Fuel, 1 of 8 bars, as of just now")
    }

    @Test func noWordingClaimsLitresPercentOrRange() {
        let readings = [live(8), live(nil), lastKnown(4, readAt: now.addingTimeInterval(-600))]
        let words = readings.flatMap { [$0.caption(now: now), $0.spoken(now: now)] }.compactMap { $0 }
        for word in ["litre", "liter", "%", "percent", "range", "reserve", "km"] {
            #expect(words.allSatisfy { !$0.lowercased().contains(word) })
        }
    }

    @Test func homeShowsLiveFuelOnceTheBikeSendsIt() {
        let parked = LastKnownBike(odometerKm: 100, fuelBars: 3, fuelReadAt: now.addingTimeInterval(-3_600), seenAt: now.addingTimeInterval(-600))
        let withoutFuel = BikeTelemetry(speedKmh: 0, rpm: 1_500, gear: nil)
        #expect(BikeStatusBox.Values(withoutFuel, standingIn: parked).fuel == lastKnown(3, readAt: now.addingTimeInterval(-3_600)))
        let withFuel = BikeTelemetry(speedKmh: 0, rpm: 1_500, gear: nil, fuelBars: 6, fuelReadAt: now)
        #expect(BikeStatusBox.Values(withFuel, standingIn: parked).fuel == live(6))
    }

    @Test func storedValuesWithoutAReadTimeUseWhenTheBikeWasSeen() {
        let old = LastKnownBike(fuelBars: 5, seenAt: now.addingTimeInterval(-600))
        #expect(BikeStatusBox.Values(old).fuel == lastKnown(5, readAt: now.addingTimeInterval(-600)))
        #expect(BikeStatusBox.Values(nil as LastKnownBike?).fuel.caption(now: now) == nil)
    }
}
