import BikeKit
import FuelKit
import Foundation
import SwiftData
import Testing
@testable import Kestrel

private let now = Date(timeIntervalSince1970: 1_900_000_000)

@MainActor
@Suite struct FuelLogTests {
    @Test func storesEveryFieldOfAFill() throws {
        let context = ModelContext(try ModelContainer.kestrelInMemory())
        context.insert(FuelFill(
            date: now,
            litres: 8,
            totalCost: 800,
            odometerKm: 1000,
            isFullTank: false,
            missedPreviousFill: true,
            brand: "Brand",
            notes: "Note",
            createdAt: now
        ))
        try context.save()

        let record = try #require(try context.fetch(FetchDescriptor<FuelFill>()).first).record
        #expect(record.date == now)
        #expect(record.litres == 8)
        #expect(record.totalCost == 800)
        #expect(record.pricePerLitre == 100)
        #expect(record.odometerKm == 1000)
        #expect(!record.isFullTank)
        #expect(record.missedPreviousFill)
        #expect(record.brand == "Brand")
        #expect(record.notes == "Note")
        #expect(record.createdAt == now)
    }

    @Test func defaultsToAFullTankWithNoCost() {
        let fill = FuelFill()
        #expect(fill.isFullTank)
        #expect(!fill.missedPreviousFill)
        #expect(fill.totalCost == nil)
    }

    @Test func remembersWhenTheOdometerWasRead() {
        let base = LastKnownBike(seenAt: now)
        let read = base.merging(BikeTelemetry(speedKmh: 0, rpm: 0, gear: nil, odometerKm: 500), at: now)
        #expect(read.odometerReadAt == now)
        let later = read.merging(BikeTelemetry(speedKmh: 0, rpm: 0, gear: nil), at: now.addingTimeInterval(60))
        #expect(later.odometerReadAt == now)
        #expect(later.odometerKm == 500)
    }

    @Test func readsTheLiveOdometerOrTheStoredOne() {
        let stored = LastKnownBike(odometerKm: 500, odometerReadAt: now.addingTimeInterval(-600), seenAt: now)
        let live = BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 0, gear: nil, odometerKm: 510))
        #expect(FuelOdometer.reading(status: live, lastKnown: stored, connection: nil, now: now) == OdometerReading(km: 510, readAt: now))
        #expect(FuelOdometer.reading(status: .disconnected, lastKnown: stored, connection: nil, now: now) == OdometerReading(km: 500, readAt: now.addingTimeInterval(-600)))
        #expect(FuelOdometer.reading(status: .disconnected, lastKnown: nil, connection: nil, now: now) == nil)
    }

    @Test func demoDataGivesAnEconomyAndARange() throws {
        let container = try #require(DemoFuelData.makeContainer(odometerKm: 5_000, now: now))
        let fills = try container.mainContext.fetch(FetchDescriptor<FuelFill>()).map(\.record)
        let statistics = FuelStatistics(fills: fills)
        #expect(statistics.tanks.count == 5)
        #expect(fills.allSatisfy { $0.notes == "Demo data" })
        let estimate = FuelRangeEstimate.estimate(
            fills: fills,
            odometer: OdometerReading(km: 5_000, readAt: now),
            rides: [],
            tankCapacityLitres: FuelPreferences.tankCapacityLitres
        )
        #expect(estimate?.distanceBasis == .odometer)
        #expect((estimate?.wholeKm ?? 0) > 0)
    }

    @Test func buildsDemoStoresWithNoneAndOneFill() throws {
        for count in [0, 1] {
            let container = try #require(DemoFuelData.makeContainer(fillCount: count, now: now))
            #expect(try container.mainContext.fetchCount(FetchDescriptor<FuelFill>()) == count)
        }
    }

    @Test func namesDemoExportsAsDemo() {
        let demo = FuelCSVExport(format: .allFields, fills: [], currencyCode: "XXX", isDemo: true)
        let real = FuelCSVExport(format: .fuelly, fills: [], currencyCode: "XXX", isDemo: false)
        #expect(demo.fileName == "Kestrel demo fuel log.csv")
        #expect(real.fileName == "Kestrel fuel log for Fuelly.csv")
    }

    @Test func writesNumbersForATextFieldInThePhonesDecimalMark() {
        #expect(FuelText.editable(1234.5, places: 1, locale: Locale(identifier: "de_DE")) == "1234,5")
        #expect(FuelText.editable(1234.5, places: 1, locale: Locale(identifier: "en_US")) == "1234.5")
        #expect(FuelEntry.number("1234,5") == 1234.5)
    }

    @Test func roundedMoneyDropsTheDecimals() {
        #expect(FuelText.roundedMoney(8900.4, code: "INR") == 8900.formatted(.currency(code: "INR").precision(.fractionLength(0))))
        #expect(!FuelText.roundedMoney(8.75, code: "INR").contains("75"))
        #expect(FuelText.roundedMoney(nil, code: "INR") == "—")
    }
}
