import Testing
@testable import BikeKit

private let tick = 0.25
private let seeds: [UInt64] = Array(1...25)

private func simulate(seed: UInt64, minutes: Double) -> [BikeStatus] {
    var simulator = MockRideSimulator(seed: seed)
    var history = [simulator.status]
    for _ in 0..<Int(minutes * 60 / tick) {
        simulator.advance(by: tick)
        history.append(simulator.status)
    }
    return history
}

private func connectionChanges(in history: [BikeStatus]) -> [BikeConnectionState] {
    history.map(\.connection).reduce(into: []) { changes, state in
        if changes.last != state {
            changes.append(state)
        }
    }
}

@Suite struct ConnectionStateTests {
    @Test func allowsOnlyStateMachineTransitions() {
        let allowed: Set<[BikeConnectionState]> = [
            [.disconnected, .connecting],
            [.connecting, .connected],
            [.connecting, .disconnected],
            [.connected, .disconnected],
        ]
        let all: [BikeConnectionState] = [.disconnected, .connecting, .connected]
        for from in all {
            for to in all {
                #expect(from.canTransition(to: to) == allowed.contains([from, to]))
            }
        }
    }

    @Test func statusDropsTelemetryUnlessConnected() {
        let telemetry = BikeTelemetry(speedKmh: 40, rpm: 4000, gear: .engaged(3))
        #expect(BikeStatus(connection: .disconnected, telemetry: telemetry).telemetry == nil)
        #expect(BikeStatus(connection: .connecting, telemetry: telemetry).telemetry == nil)
        #expect(BikeStatus(connection: .connected, telemetry: telemetry).telemetry == telemetry)
    }
}

@Suite struct MockRideSimulatorTests {
    @Test(arguments: seeds)
    func connectionFollowsStateMachineAndLoops(seed: UInt64) {
        let changes = connectionChanges(in: simulate(seed: seed, minutes: 15))

        #expect(changes.first == .disconnected)
        for (from, to) in zip(changes, changes.dropFirst()) {
            #expect(from.canTransition(to: to), "\(from) -> \(to)")
        }
        let fullCycles = zip(changes, zip(changes.dropFirst(), changes.dropFirst(2)))
            .filter { $0 == .connecting && $1.0 == .connected && $1.1 == .disconnected }
        #expect(fullCycles.count >= 2)
    }

    @Test(arguments: seeds)
    func telemetryStaysWithinRealisticBounds(seed: UInt64) {
        for status in simulate(seed: seed, minutes: 15) {
            guard let telemetry = status.telemetry else {
                #expect(status.connection != .connected)
                continue
            }
            #expect((0...Int(MockRideSimulator.maxSpeedKmh)).contains(telemetry.speedKmh))
            #expect((0...MockRideSimulator.redlineRPM).contains(telemetry.rpm))
            if case .engaged(let gear) = telemetry.gear {
                #expect((1...MockRideSimulator.gearCount).contains(gear))
            }
            if telemetry.speedKmh > 0 {
                #expect(telemetry.gear != .neutral)
                #expect(telemetry.rpm >= 1000)
            }
            if telemetry.speedKmh > 55, case .engaged(let gear) = telemetry.gear {
                #expect(gear >= 3)
            }
        }
    }

    @Test(arguments: seeds)
    func coversParkedAndRidingStates(seed: UInt64) {
        let telemetry = simulate(seed: seed, minutes: 15).compactMap(\.telemetry)

        #expect(telemetry.contains { $0.speedKmh == 0 && $0.rpm == 0 })
        #expect(telemetry.contains { $0.speedKmh == 0 && $0.rpm > 0 })
        #expect(telemetry.contains { $0.speedKmh >= 20 })
        #expect(Set(telemetry.map(\.gear)).count >= 4)
    }

    @Test func ridesVaryBetweenSeeds() {
        let topSpeeds = Set(seeds.map { seed in
            simulate(seed: seed, minutes: 5).compactMap(\.telemetry?.speedKmh).max() ?? 0
        })
        #expect(topSpeeds.count > seeds.count / 2)
    }

    @Test func sameSeedIsDeterministic() {
        #expect(simulate(seed: 7, minutes: 3) == simulate(seed: 7, minutes: 3))
    }
}

@MainActor
@Suite struct MockBikeServiceTests {
    @Test func startsDisconnectedAndPublishesCurrentStatus() async {
        let service = MockBikeService(seed: 1)
        var updates = service.statusUpdates().makeAsyncIterator()

        #expect(service.status == .disconnected)
        #expect(await updates.next() == .disconnected)
    }

    @Test func ticksAdvanceThroughConnectingToConnected() throws {
        let service = MockBikeService(seed: 3)
        var seen: [BikeConnectionState] = [service.status.connection]
        for _ in 0..<2_000 {
            service.tick()
            if seen.last != service.status.connection {
                seen.append(service.status.connection)
            }
        }
        #expect(seen.first == .disconnected)
        let connecting = try #require(seen.firstIndex(of: .connecting))
        let connected = try #require(seen.firstIndex(of: .connected))
        #expect(connecting < connected)
    }

    @Test func overrideIsPublishedAndHoldsUntilResumed() async {
        let service = MockBikeService(seed: 1)
        var updates = service.statusUpdates().makeAsyncIterator()
        _ = await updates.next()

        let forced = BikeStatus(
            connection: .connected,
            telemetry: BikeTelemetry(speedKmh: 88, rpm: 7200, gear: .engaged(5))
        )
        service.override(forced)
        #expect(service.isOverridden)
        #expect(await updates.next() == forced)

        for _ in 0..<400 {
            service.tick()
        }
        #expect(service.status == forced)

        service.resumeSimulation()
        #expect(!service.isOverridden)
        #expect(service.status == .disconnected)
        #expect(await updates.next() == .disconnected)
    }

    @Test func overrideCanForceDisconnect() {
        let service = MockBikeService(seed: 5)
        for _ in 0..<2_000 where service.status.connection != .connected {
            service.tick()
        }
        #expect(service.status.connection == .connected)
        service.override(.disconnected)
        service.tick()
        #expect(service.status == .disconnected)
        #expect(service.status.telemetry == nil)
    }

    @Test func previewInitialiserStartsOverridden() {
        let parked = BikeStatus(
            connection: .connected,
            telemetry: BikeTelemetry(speedKmh: 0, rpm: 1450, gear: .neutral)
        )
        let service = MockBikeService(status: parked)
        #expect(service.isOverridden)
        #expect(service.status == parked)
    }
}
