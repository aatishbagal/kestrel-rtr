import Testing
import BikeProtocol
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

private func simulateReadings(seed: UInt64, minutes: Double) -> [(status: BikeStatus, reading: MockClusterReading)] {
    var simulator = MockRideSimulator(seed: seed)
    var history: [(status: BikeStatus, reading: MockClusterReading)] = []
    for _ in 0..<Int(minutes * 60 / tick) {
        simulator.advance(by: tick)
        history.append((simulator.status, simulator.clusterReading))
    }
    return history
}

private func connectedSessions(in history: [BikeStatus]) -> [[BikeTelemetry]] {
    history.reduce(into: [[BikeTelemetry]]()) { sessions, status in
        guard let telemetry = status.telemetry else {
            if sessions.last?.isEmpty == false {
                sessions.append([])
            }
            return
        }
        if sessions.isEmpty {
            sessions.append([])
        }
        sessions[sessions.count - 1].append(telemetry)
    }
    .filter { !$0.isEmpty }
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
        #expect(simulate(seed: 7, minutes: 15) == simulate(seed: 7, minutes: 15))
    }
}

@Suite struct MockClusterDataTests {
    @Test(arguments: seeds)
    func connectedTelemetryCarriesEveryClusterField(seed: UInt64) {
        for telemetry in simulate(seed: seed, minutes: 15).compactMap(\.telemetry) {
            #expect(telemetry.odometerKm != nil)
            #expect(telemetry.fuelBars != nil)
            #expect(telemetry.distanceToEmptyKm != nil)
            #expect(telemetry.topSpeedKmh != nil)
            #expect(telemetry.averageSpeedKmh != nil)
            #expect(telemetry.warningCode != nil)
        }
    }

    @Test(arguments: seeds)
    func clusterFieldsStayWithinRealisticBounds(seed: UInt64) {
        let maxRange = Int(MockRideSimulator.tankLitres * MockRideSimulator.kmPerLitre)
        for telemetry in simulate(seed: seed, minutes: 15).compactMap(\.telemetry) {
            #expect((0...MockRideSimulator.fuelBarCount).contains(telemetry.fuelBars ?? -1))
            #expect((0...maxRange).contains(telemetry.distanceToEmptyKm ?? -1))
            #expect((0...Int(MockRideSimulator.maxSpeedKmh)).contains(telemetry.topSpeedKmh ?? -1))
            #expect((0...(telemetry.topSpeedKmh ?? 0)).contains(telemetry.averageSpeedKmh ?? -1))
            #expect(([0] + Array(MockRideSimulator.warningCodes)).contains(telemetry.warningCode ?? -1))
        }
    }

    @Test(arguments: seeds)
    func odometerOnlyAccumulates(seed: UInt64) throws {
        let readings = simulate(seed: seed, minutes: 15).compactMap(\.telemetry?.odometerKm)
        let first = try #require(readings.first)
        #expect(MockRideSimulator.odometerStartRangeKm.contains(first))
        for (previous, next) in zip(readings, readings.dropFirst()) {
            #expect(next >= previous)
        }
        #expect(try #require(readings.last) > first)
    }

    @Test(arguments: seeds)
    func fuelAndRangeOnlyDropWithinAConnection(seed: UInt64) {
        for session in connectedSessions(in: simulate(seed: seed, minutes: 15)) {
            for (previous, next) in zip(session, session.dropFirst()) {
                #expect((next.fuelBars ?? 0) <= (previous.fuelBars ?? 0))
                #expect((next.distanceToEmptyKm ?? 0) <= (previous.distanceToEmptyKm ?? 0))
            }
        }
    }

    @Test(arguments: seeds)
    func topSpeedCoversEverySpeedInTheRide(seed: UInt64) {
        for session in connectedSessions(in: simulate(seed: seed, minutes: 15)) {
            var highest = 0
            for telemetry in session {
                highest = max(highest, telemetry.speedKmh)
                #expect((telemetry.topSpeedKmh ?? 0) >= highest)
            }
        }
    }

    @Test func fuelStartsAtVariedLevelsIncludingLow() {
        let startingBars = seeds.compactMap { simulate(seed: $0, minutes: 2).compactMap(\.telemetry?.fuelBars).first }
        #expect(Set(startingBars).count >= 4)
        #expect(startingBars.contains { $0 < MockRideSimulator.lowFuelBars })
    }

    @Test func distanceToEmptyFollowsFuel() {
        let telemetry = seeds.flatMap { simulate(seed: $0, minutes: 5).compactMap(\.telemetry) }
        let lowRange = telemetry.filter { ($0.fuelBars ?? 0) < MockRideSimulator.lowFuelBars }.compactMap(\.distanceToEmptyKm)
        let fullRange = telemetry.filter { ($0.fuelBars ?? 0) == MockRideSimulator.fuelBarCount }.compactMap(\.distanceToEmptyKm)
        #expect(!lowRange.isEmpty && !fullRange.isEmpty)
        #expect((lowRange.max() ?? 0) < (fullRange.min() ?? 0))
    }

    @Test func occasionalNoSpeedReadingHoldsTheLastSpeed() {
        let history = seeds.flatMap { simulateReadings(seed: $0, minutes: 15) }
        let missing = history.indices.filter { history[$0].reading.speedMissing && history[$0].status.telemetry != nil }
        #expect(!missing.isEmpty)
        for index in missing where index > 0 {
            #expect(history[index].status.telemetry?.speedKmh == history[index - 1].status.telemetry?.speedKmh)
        }
    }

    @Test func occasionalWarningCode() {
        let codes = seeds.flatMap { simulate(seed: $0, minutes: 15).compactMap(\.telemetry?.warningCode) }
        #expect(codes.contains(0))
        #expect(codes.contains { $0 != 0 })
        #expect(codes.filter { $0 != 0 }.count < codes.count / 4)
    }
}

@Suite struct MockN112PipelineTests {
    private func reading(speed: Int, missing: Bool = false, gear: Int = 3) -> MockClusterReading {
        MockClusterReading(
            speedKmh: speed, speedMissing: missing, rpm: 6_150, gear: gear, odometerTenthsKm: 123_456,
            fuelBars: 5, distanceToEmptyKm: 190, topSpeedKmh: 104, averageSpeedKmh: 37, warningCode: 2
        )
    }

    @Test func encodesTheDocumentedRecords() {
        let bytes = MockN112Encoder.records(for: reading(speed: 42))
        var parser = N112StreamParser()
        let events = parser.consume(bytes)
        #expect(events == [
            .record(.speed(N112Speed(raw: 42, unit: .kilometres))),
            .record(.rpm(6_150)),
            .record(.gear(3)),
            .record(.odometer(N112Odometer(raw: 123_456, unit: .kilometres))),
            .record(.fuel(rawBars: 5)),
            .record(.distanceToEmpty(190)),
            .record(.topSpeed(kilometresPerHour: 104)),
            .record(.averageSpeed(N112Speed(raw: 37, unit: .kilometres))),
            .record(.warning(2)),
        ])
    }

    @Test func missingSpeedIsTheNoReadingSentinel() {
        #expect(MockN112Encoder.records(for: reading(speed: 42, missing: true))[1] == N112Speed.noReading)
    }

    @Test(arguments: Array<UInt64>(1...40))
    func decodesThroughAwkwardChunks(seed: UInt64) {
        var pipeline = MockN112Pipeline(seed: seed)
        let telemetry = pipeline.decode(reading(speed: 42))
        #expect(telemetry == BikeTelemetry(
            speedKmh: 42, rpm: 6_150, gear: .engaged(3), odometerKm: 12_345.6, fuelBars: 5,
            distanceToEmptyKm: 190, topSpeedKmh: 104, averageSpeedKmh: 37, warningCode: 2
        ))
    }

    @Test func holdsSpeedThroughANoReading() {
        var pipeline = MockN112Pipeline(seed: 1)
        _ = pipeline.decode(reading(speed: 58))
        #expect(pipeline.decode(reading(speed: 61, missing: true))?.speedKmh == 58)
        #expect(pipeline.decode(reading(speed: 61))?.speedKmh == 61)
    }

    @Test func neutralGearDecodesAsNeutral() {
        var pipeline = MockN112Pipeline(seed: 1)
        #expect(pipeline.decode(reading(speed: 0, gear: 0))?.gear == .neutral)
    }

    @Test func resetForgetsTheLastSpeed() {
        var pipeline = MockN112Pipeline(seed: 1)
        _ = pipeline.decode(reading(speed: 58))
        pipeline.reset()
        #expect(pipeline.decode(reading(speed: 61, missing: true)) == nil)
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
