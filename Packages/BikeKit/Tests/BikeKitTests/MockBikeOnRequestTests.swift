import BikeProtocol
import Foundation
import Testing
@testable import BikeKit

@Suite struct MockBikeOnRequestTests {
    private static let tick = 0.25
    private static let seeds: [UInt64] = Array(1...10)

    private static func simulator(seed: UInt64) -> MockRideSimulator {
        MockRideSimulator(seed: seed, behaviour: .onRequest(odometerKm: 6_240, fuelLitres: 8.5))
    }

    private static func run(_ simulator: inout MockRideSimulator, seconds: Double, from start: Double = 0) -> [BikeStatus] {
        (0..<Int(seconds / tick)).map { index in
            simulator.advance(by: tick, at: Date(timeIntervalSinceReferenceDate: 800_000_000 + start + Double(index + 1) * tick))
            return simulator.status
        }
    }

    @Test(arguments: seeds) func connectsOnceAndStandsStillUntilAsked(seed: UInt64) throws {
        var simulator = Self.simulator(seed: seed)
        let history = Self.run(&simulator, seconds: 600)
        let connected = try #require(history.firstIndex { $0.connection == .connected })
        #expect(Double(connected) * Self.tick <= 3)
        #expect(history[connected...].allSatisfy { $0.connection == .connected })
        #expect(history.allSatisfy { ($0.telemetry?.speedKmh ?? 0) == 0 })
        #expect(history.last?.telemetry?.odometerKm == 6_240)
        #expect(history.last?.telemetry?.fuelBars == 6)
    }

    @Test(arguments: seeds) func ridesWithoutDroppingOutAndStopsWhenAsked(seed: UInt64) throws {
        var simulator = Self.simulator(seed: seed)
        _ = Self.run(&simulator, seconds: 10)
        simulator.setRideRequested(true)
        let ride = Self.run(&simulator, seconds: 900, from: 10)
        #expect(ride.allSatisfy { $0.connection == .connected && $0.telemetry?.fuelBars != nil })
        #expect(ride.contains { ($0.telemetry?.speedKmh ?? 0) > 20 })
        let end = try #require(ride.last?.telemetry?.odometerKm)
        #expect(end > 6_242)

        simulator.setRideRequested(false)
        let after = Self.run(&simulator, seconds: 120, from: 910)
        #expect(after.allSatisfy { $0.connection == .connected && $0.telemetry?.speedKmh == 0 })
    }

    @Test func aRideAskedForBeforeTheBikeConnectsStartsOnceItDoes() {
        var simulator = Self.simulator(seed: 3)
        simulator.setRideRequested(true)
        let history = Self.run(&simulator, seconds: 30)
        #expect(history.contains { ($0.telemetry?.speedKmh ?? 0) > 10 })
    }

    @Test func theAutomaticMockIgnoresRideRequests() {
        var asked = MockRideSimulator(seed: 5)
        var left = MockRideSimulator(seed: 5)
        asked.setRideRequested(true)
        #expect(Self.run(&asked, seconds: 300) == Self.run(&left, seconds: 300))
    }
}
