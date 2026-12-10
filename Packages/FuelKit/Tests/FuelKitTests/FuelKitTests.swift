import Foundation
import Testing
@testable import FuelKit

private let utc = TimeZone(secondsFromGMT: 0) ?? .gmt

private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar
}

// Noon UTC on a made-up date, `day` days after 1 January 2030.
private func date(_ day: Int) -> Date {
    Date(timeIntervalSince1970: 1_893_499_200 + Double(day) * 86_400)
}

private func fill(
    _ day: Int,
    litres: Double = 10,
    odometer: Double,
    cost: Double? = 1000,
    full: Bool = true,
    missed: Bool = false
) -> FuelFillRecord {
    FuelFillRecord(date: date(day), litres: litres, totalCost: cost, odometerKm: odometer, isFullTank: full, missedPreviousFill: missed)
}

private func ride(_ day: Int, km: Double, hours: Double = 1) -> FuelRide {
    FuelRide(startDate: date(day), distanceKm: km, movingSeconds: hours * 3600)
}

@Suite struct TankTests {
    @Test func measuresEachTankFromTheLaterFill() {
        let statistics = FuelStatistics(fills: [
            fill(0, odometer: 1000),
            fill(10, litres: 10, odometer: 1400),
            fill(20, litres: 10, odometer: 1900),
        ])
        #expect(statistics.tanks.map(\.kmPerLitre) == [40, 50])
        #expect(statistics.overallKmPerLitre == 45)
        #expect(statistics.lastTank?.kmPerLitre == 50)
        #expect(statistics.bestTank?.kmPerLitre == 50)
        #expect(statistics.worstTank?.kmPerLitre == 40)
        #expect(statistics.costPerKm == 2000.0 / 900)
    }

    @Test func ordersByDateNotByEntry() {
        let statistics = FuelStatistics(fills: [fill(10, odometer: 1400), fill(0, odometer: 1000)])
        #expect(statistics.tanks.map(\.distanceKm) == [400])
    }

    @Test func addsPartialFillsToTheTankTheyFallIn() {
        let statistics = FuelStatistics(fills: [
            fill(0, odometer: 1000),
            fill(5, litres: 4, odometer: 1200, cost: 400, full: false),
            fill(10, litres: 6, odometer: 1400, cost: 600),
        ])
        #expect(statistics.tanks.count == 1)
        #expect(statistics.tanks.first?.litres == 10)
        #expect(statistics.tanks.first?.kmPerLitre == 40)
        #expect(statistics.tanks.first?.cost == 1000)
    }

    @Test func skipsATankWithAMissedFill() {
        let statistics = FuelStatistics(fills: [
            fill(0, odometer: 1000),
            fill(10, odometer: 1800, missed: true),
            fill(20, odometer: 2200),
        ])
        #expect(statistics.tanks.map(\.kmPerLitre) == [40])
    }

    @Test func skipsATankWithAMissedPartialFill() {
        let statistics = FuelStatistics(fills: [
            fill(0, odometer: 1000),
            fill(5, odometer: 1300, full: false, missed: true),
            fill(10, odometer: 1400),
        ])
        #expect(statistics.tanks.isEmpty)
        #expect(statistics.overallKmPerLitre == nil)
    }

    @Test func skipsATankWhoseOdometerGoesBackwards() {
        #expect(FuelStatistics(fills: [fill(0, odometer: 2000), fill(10, odometer: 1500)]).tanks.isEmpty)
        let partialBackwards = FuelStatistics(fills: [
            fill(0, odometer: 1000),
            fill(5, odometer: 900, full: false),
            fill(10, odometer: 1400),
        ])
        #expect(partialBackwards.tanks.isEmpty)
    }

    @Test func skipsATankWithNoDistance() {
        #expect(FuelStatistics(fills: [fill(0, odometer: 1000), fill(10, odometer: 1000)]).tanks.isEmpty)
    }

    @Test func hasNothingWithNoDataOrASingleFill() {
        for fills in [[], [fill(0, odometer: 1000)]] {
            let statistics = FuelStatistics(fills: fills)
            #expect(statistics.tanks.isEmpty)
            #expect(statistics.overallKmPerLitre == nil)
            #expect(statistics.costPerKm == nil)
            #expect(statistics.bestTank == nil)
        }
    }

    @Test func leavesUnpricedTanksOutOfCostPerKm() {
        let statistics = FuelStatistics(fills: [
            fill(0, odometer: 1000),
            fill(10, odometer: 1400, cost: 800),
            fill(20, odometer: 1900, cost: nil),
        ])
        #expect(statistics.tanks.count == 2)
        #expect(statistics.costPerKm == 2)
    }

    @Test func totalsSpendByMonth() {
        let statistics = FuelStatistics(fills: [
            fill(0, odometer: 1000, cost: 500),
            fill(10, odometer: 1400, cost: 700),
            fill(40, odometer: 1800, cost: 900),
            fill(70, odometer: 2200, cost: nil),
        ])
        #expect(statistics.spend(inMonthOf: date(20), calendar: calendar) == 1200)
        #expect(statistics.spend(inMonthOf: date(40), calendar: calendar) == 900)
        #expect(statistics.spend(inMonthOf: date(70), calendar: calendar) == nil)
        #expect(statistics.monthlySpend(calendar: calendar).count == 2)
    }

    @Test func averagesTheRideSpeedInsideEachTank() {
        let statistics = FuelStatistics(
            fills: [fill(0, odometer: 1000), fill(10, odometer: 1400), fill(20, odometer: 1800)],
            rides: [ride(2, km: 20), ride(4, km: 100, hours: 2), ride(25, km: 50)]
        )
        #expect(statistics.tanks.first?.averageRideSpeedKmh == 40)
        #expect(statistics.tanks.last?.averageRideSpeedKmh == nil)
    }
}

@Suite struct RangeTests {
    // 40 km/l over one tank, with the last full fill at 1400 km on day 10.
    private let fills = [fill(0, odometer: 1000), fill(10, odometer: 1400)]

    private func estimate(
        _ fills: [FuelFillRecord],
        odometer: OdometerReading? = nil,
        rides: [FuelRide] = [],
        capacity: Double = 10,
        reserve: Double? = nil
    ) -> FuelRangeEstimate? {
        FuelRangeEstimate.estimate(fills: fills, odometer: odometer, rides: rides, tankCapacityLitres: capacity, reserveLitres: reserve)
    }

    @Test func usesTheOdometerSinceTheLastFullFill() throws {
        let result = try #require(estimate(fills, odometer: OdometerReading(km: 1500, readAt: date(12))))
        #expect(result.distanceBasis == .odometer)
        #expect(result.distanceSinceFillKm == 100)
        #expect(result.remainingLitres == 7.5)
        #expect(result.rangeKm == 300)
        #expect(result.tanksUsed == 1)
        #expect(result.uncountedTopUps == 0)
    }

    @Test func stopsShortOfAReserve() {
        let odometer = OdometerReading(km: 1500, readAt: date(12))
        #expect(estimate(fills, odometer: odometer, reserve: 2)?.rangeKm == 220)
        #expect(estimate(fills, odometer: odometer, reserve: 9)?.rangeKm == 0)
    }

    @Test func neverGoesBelowZero() throws {
        let result = try #require(estimate(fills, odometer: OdometerReading(km: 3000, readAt: date(12))))
        #expect(result.remainingLitres == 0)
        #expect(result.rangeKm == 0)
    }

    @Test func fallsBackToRidesSinceTheFill() throws {
        let rides = [ride(5, km: 500), ride(11, km: 40), ride(12, km: 80)]
        let result = try #require(estimate(fills, rides: rides))
        #expect(result.distanceBasis == .rides)
        #expect(result.distanceSinceFillKm == 120)
        #expect(result.rangeKm == 280)
    }

    @Test func ignoresAnOdometerReadBeforeTheFillOrBelowIt() {
        let early = OdometerReading(km: 1400, readAt: date(9))
        let low = OdometerReading(km: 1200, readAt: date(12))
        for odometer in [early, low] {
            let result = estimate(fills, odometer: odometer, rides: [ride(11, km: 40)])
            #expect(result?.distanceBasis == .rides)
            #expect(result?.distanceSinceFillKm == 40)
        }
    }

    @Test func countsTopUpsItLeavesOut() {
        let withTopUp = fills + [fill(11, litres: 3, odometer: 1450, full: false)]
        let result = estimate(withTopUp, odometer: OdometerReading(km: 1500, readAt: date(12)))
        #expect(result?.uncountedTopUps == 1)
        #expect(result?.rangeKm == 300)
    }

    @Test func givesNothingWithoutAValidTank() {
        #expect(estimate([]) == nil)
        #expect(estimate([fill(0, odometer: 1000)]) == nil)
        #expect(estimate([fill(0, odometer: 1000), fill(10, odometer: 1400, missed: true)]) == nil)
        #expect(estimate(fills, capacity: 0) == nil)
    }

    @Test func roundsDownToWholeKilometres() {
        let fills = [fill(0, odometer: 1000), fill(10, litres: 9, odometer: 1400)]
        let result = estimate(fills, odometer: OdometerReading(km: 1500, readAt: date(12)))
        #expect(result?.wholeKm == 344)
        let exact = estimate(self.fills, odometer: OdometerReading(km: 1500, readAt: date(12)), capacity: 12)
        #expect(exact?.wholeKm == 380)
    }
}

@Suite struct OdometerSuggestionTests {
    @Test func prefersTheBikesReading() {
        let reading = OdometerReading(km: 1550, readAt: date(12))
        let suggestion = OdometerSuggestion.suggest(odometer: reading, fills: [fill(10, odometer: 1400)], rides: [ride(11, km: 40)])
        #expect(suggestion == .bike(reading))
    }

    @Test func usesTheBikesReadingWhenThereIsNoFillYet() {
        let reading = OdometerReading(km: 500, readAt: date(0))
        #expect(OdometerSuggestion.suggest(odometer: reading, fills: [], rides: [])?.km == 500)
    }

    @Test func addsRidesToTheLastFillWhenTheReadingIsOldOrAbsent() {
        let fills = [fill(10, odometer: 1400)]
        let rides = [ride(11, km: 40.04)]
        #expect(OdometerSuggestion.suggest(odometer: nil, fills: fills, rides: rides) == .lastFillPlusRides(km: 1440))
        let old = OdometerReading(km: 1400, readAt: date(9))
        #expect(OdometerSuggestion.suggest(odometer: old, fills: fills, rides: rides) == .lastFillPlusRides(km: 1440))
    }

    @Test func suggestsNothingWithoutAnyData() {
        #expect(OdometerSuggestion.suggest(odometer: nil, fills: [], rides: [ride(1, km: 10)]) == nil)
    }
}

@Suite struct EntryTests {
    @Test func readsADotOrAComma() {
        #expect(FuelEntry.number("5.5") == 5.5)
        #expect(FuelEntry.number("5,5") == 5.5)
        #expect(FuelEntry.number(" 12 ") == 12)
        #expect(FuelEntry.number("") == nil)
        #expect(FuelEntry.number("1.2.3") == nil)
        #expect(FuelEntry.number("-4") == nil)
        #expect(FuelEntry.number("inf") == nil)
        #expect(FuelEntry.positive("0") == nil)
    }

    @Test func flagsAnOdometerBelowThePreviousFill() {
        let fills = [fill(0, odometer: 1000), fill(10, odometer: 1400)]
        #expect(FuelEntry.isOdometerBelowPrevious(1300, date: date(11), in: fills))
        #expect(!FuelEntry.isOdometerBelowPrevious(1400, date: date(11), in: fills))
        #expect(!FuelEntry.isOdometerBelowPrevious(1100, date: date(5), in: fills))
        #expect(!FuelEntry.isOdometerBelowPrevious(1100, date: date(10), in: fills, excluding: fills[1].id))
    }

    @Test func roundsTheTotalToTwoPlaces() {
        #expect(FuelEntry.totalCost(pricePerLitre: 100.333, litres: 3) == 301)
    }
}

@Suite struct CSVTests {
    private let fills = [
        FuelFillRecord(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID(),
            date: date(0),
            litres: 10.5,
            totalCost: 1050,
            odometerKm: 12_000.5,
            brand: "Brand, \"A\"",
            notes: "first line\nsecond line"
        ),
        FuelFillRecord(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID(),
            date: date(10),
            litres: 4,
            odometerKm: 12_200,
            isFullTank: false,
            missedPreviousFill: true
        ),
    ]

    @Test func writesEveryFieldWithAHeader() {
        let csv = FuelCSV.plain(fills.reversed(), currencyCode: "XXX", timeZone: utc)
        #expect(csv == """
        id,date,litres,total_cost,price_per_litre,currency,odometer_km,full_tank,missed_previous_fill,brand,notes,created_at\r
        00000000-0000-0000-0000-000000000001,2030-01-01T12:00:00Z,10.5,1050,100,XXX,12000.5,true,false,"Brand, ""A\""","first line
        second line",2030-01-01T12:00:00Z\r
        00000000-0000-0000-0000-000000000002,2030-01-11T12:00:00Z,4,,,,12200,false,true,,,2030-01-11T12:00:00Z\r

        """)
    }

    @Test func writesTheFuellyColumns() {
        let csv = FuelCSV.fuelly(fills, timeZone: utc)
        #expect(csv == """
        fuelup_date,odometer,litres,price,partial_fuelup,missed_fuelup,brand,notes\r
        2030-01-01,12000.5,10.5,100,0,0,"Brand, ""A\""","first line
        second line"\r
        2030-01-11,12200,4,,1,1,,\r

        """)
    }

    @Test func quotesCommasQuotesAndBothKindsOfLineBreak() {
        #expect(FuelCSV.field("plain") == "plain")
        #expect(FuelCSV.field("a,b") == "\"a,b\"")
        #expect(FuelCSV.field("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(FuelCSV.field("a\nb") == "\"a\nb\"")
        #expect(FuelCSV.field("a\r\nb") == "\"a\r\nb\"")
    }

    // A decimal-comma phone must not change the files.
    @Test func keepsDotsWhereTheLocaleUsesACommaDecimal() {
        let comma = 10.5.formatted(.number.locale(Locale(identifier: "de_DE")))
        #expect(comma == "10,5")
        #expect(FuelCSV.decimal(10.5, places: 3) == "10.5")
        #expect(FuelCSV.decimal(12_345.678, places: 1) == "12345.7")
        #expect(FuelCSV.plain(fills, currencyCode: "EUR", timeZone: utc).contains(",10.5,1050,100,EUR,12000.5,"))
    }

    @Test func writesOnlyTheHeaderWithNoFills() {
        #expect(FuelCSV.fuelly([], timeZone: utc) == FuelCSV.fuellyHeader.joined(separator: ",") + "\r\n")
    }
}
