import Foundation
import Testing
import BikeProtocol
@testable import BikeKit

private let tick = 0.25
private let seeds: [UInt64] = Array(1...25)
private let startTime = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func time(ofTick index: Int) -> Date {
    startTime.addingTimeInterval(Double(index + 1) * tick)
}

private func simulate(seed: UInt64, minutes: Double) -> [BikeStatus] {
    var simulator = MockRideSimulator(seed: seed)
    var history = [simulator.status]
    for index in 0..<Int(minutes * 60 / tick) {
        simulator.advance(by: tick, at: time(ofTick: index))
        history.append(simulator.status)
    }
    return history
}

private func simulateReadings(seed: UInt64, minutes: Double) -> [(status: BikeStatus, reading: MockClusterReading)] {
    var simulator = MockRideSimulator(seed: seed)
    var history: [(status: BikeStatus, reading: MockClusterReading)] = []
    for index in 0..<Int(minutes * 60 / tick) {
        simulator.advance(by: tick, at: time(ofTick: index))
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
    func connectedTelemetryCarriesTheSnapshotFieldsAndNoRange(seed: UInt64) {
        for (status, reading) in simulateReadings(seed: seed, minutes: 15) {
            guard let telemetry = status.telemetry else { continue }
            #expect(telemetry.odometerKm != nil)
            #expect((telemetry.fuelBars == nil) == (reading.unreadableFuel != nil))
            #expect(telemetry.distanceToEmptyKm == nil)
            #expect(telemetry.topSpeedKmh != nil)
            #expect(telemetry.warningCode != nil)
        }
    }

    @Test(arguments: seeds)
    func clusterFieldsStayWithinRealisticBounds(seed: UInt64) {
        for telemetry in simulate(seed: seed, minutes: 15).compactMap(\.telemetry) {
            #expect(telemetry.fuelBars.map(BikeTelemetry.fuelBarRange.contains) ?? true)
            #expect((0...Int(MockRideSimulator.maxSpeedKmh)).contains(telemetry.topSpeedKmh ?? -1))
            if let average = telemetry.averageSpeedKmh {
                #expect((0...(telemetry.topSpeedKmh ?? 0)).contains(average))
            }
            #expect([MockRideSimulator.warningCodes.0, MockRideSimulator.warningCodes.1].contains(telemetry.warningCode ?? -1))
        }
    }

    @Test(arguments: seeds)
    func odometerHasATenthAndOnlyAccumulates(seed: UInt64) throws {
        let readings = simulate(seed: seed, minutes: 15).compactMap(\.telemetry?.odometerKm)
        let first = try #require(readings.first)
        #expect(MockRideSimulator.odometerStartRangeKm.contains(first))
        for (previous, next) in zip(readings, readings.dropFirst()) {
            #expect(next >= previous)
        }
        for reading in readings {
            #expect(abs(reading * 10 - (reading * 10).rounded()) < 1e-6)
        }
    }

    @Test(arguments: seeds)
    func snapshotValuesHoldWithinAConnection(seed: UInt64) {
        for session in connectedSessions(in: simulate(seed: seed, minutes: 15)) {
            #expect(Set(session.map(\.fuelBars)).count == 1)
            #expect(Set(session.map(\.odometerKm)).count == 1)
            #expect(Set(session.map(\.topSpeedKmh)).count == 1)
        }
    }

    @Test(arguments: seeds)
    func topSpeedAtStartCoversEarlierRides(seed: UInt64) {
        var highest = 0
        for session in connectedSessions(in: simulate(seed: seed, minutes: 15)) {
            #expect((session.first?.topSpeedKmh ?? 0) >= highest)
            highest = max(highest, session.map(\.speedKmh).max() ?? 0)
        }
    }

    @Test(arguments: seeds)
    func gearIsUnknownUntilTheFirstChange(seed: UInt64) {
        for session in connectedSessions(in: simulate(seed: seed, minutes: 15)) {
            #expect(session.first?.gear == nil)
            if let known = session.firstIndex(where: { $0.gear != nil }) {
                #expect(session[known...].allSatisfy { $0.gear != nil })
            }
        }
    }

    @Test(arguments: seeds)
    func averageSpeedAppearsOnlyOnceMoving(seed: UInt64) {
        for session in connectedSessions(in: simulate(seed: seed, minutes: 15)) {
            let firstMoving = session.firstIndex { $0.speedKmh > 0 } ?? session.endIndex
            #expect(session[..<firstMoving].allSatisfy { $0.averageSpeedKmh == nil })
        }
    }

    @Test func coversEveryUIState() {
        let telemetry = seeds.flatMap { simulate(seed: $0, minutes: 15).compactMap(\.telemetry) }
        #expect(telemetry.contains { $0.gear == nil })
        #expect(telemetry.contains { $0.gear == .neutral })
        #expect(telemetry.contains { $0.gear == .engaged(1) })
        #expect(telemetry.contains { $0.averageSpeedKmh != nil })
        #expect(telemetry.contains { $0.averageSpeedKmh == nil })
        #expect(Set(telemetry.compactMap(\.fuelBars)) == Set(BikeTelemetry.fuelBarRange))
    }

    @Test func coversEveryFuelGaugeState() {
        let history = seeds.flatMap { simulateReadings(seed: $0, minutes: 15) }
        let connected = history.filter { $0.status.telemetry != nil }
        #expect(Set(connected.compactMap(\.reading.unreadableFuel)) == Set(MockRideSimulator.unreadableFuelBytes))
        #expect(connected.contains { $0.reading.unreadableFuel != nil && $0.status.telemetry?.fuelBars == nil })
        for bars in [8, 7, 4, 2, 1] {
            #expect(connected.contains { $0.status.telemetry?.fuelBars == bars && $0.status.telemetry?.fuelReadAt != nil })
        }
    }

    @Test(arguments: seeds)
    func fuelIsReadOnceRightAfterStart(seed: UInt64) {
        let history = simulate(seed: seed, minutes: 15)
        var sessionStart: Date?
        for (index, status) in history.enumerated() {
            guard let telemetry = status.telemetry else {
                sessionStart = nil
                continue
            }
            let tickTime = index == 0 ? startTime : time(ofTick: index - 1)
            let start = sessionStart ?? tickTime
            sessionStart = start
            if telemetry.fuelBars != nil {
                #expect(telemetry.fuelReadAt == start)
            } else {
                #expect(telemetry.fuelReadAt == nil)
            }
        }
    }

    @Test func fuelStartsAtVariedLevelsIncludingLow() {
        let startingBars = seeds.compactMap { simulate(seed: $0, minutes: 2).compactMap(\.telemetry?.fuelBars).first }
        #expect(Set(startingBars).count >= 4)
        #expect(startingBars.contains { $0 < MockRideSimulator.lowFuelBars })
    }

    @Test func occasionalNoSpeedReadingHoldsTheLastSpeed() {
        let history = seeds.flatMap { simulateReadings(seed: $0, minutes: 15) }
        let missing = history.indices.filter { history[$0].reading.speedMissing && history[$0].status.telemetry != nil }
        #expect(!missing.isEmpty)
        for index in missing where index > 0 {
            #expect(history[index].status.telemetry?.speedKmh == history[index - 1].status.telemetry?.speedKmh)
        }
    }

    @Test func warningByteAlternates() {
        for session in connectedSessions(in: simulate(seed: 3, minutes: 15)) {
            for (previous, next) in zip(session, session.dropFirst()) {
                #expect(previous.warningCode != next.warningCode)
            }
        }
    }
}

@Suite struct MockN112PipelineTests {
    private func reading(speed: Int, missing: Bool = false, gear: Int = 3) -> MockClusterReading {
        MockClusterReading(
            speedKmh: speed, speedMissing: missing, rpm: 6_150, gear: gear, odometerTenthsKm: 123_456,
            fuelBars: 5, topSpeedKmh: 104, averageSpeedKmh: 37, warningCode: 2
        )
    }

    @Test func snapshotCarriesTheOneTimeRecords() {
        var parser = N112StreamParser()
        #expect(parser.consume(MockN112Encoder.snapshot(for: reading(speed: 42))) == [
            .record(.raw(tag: .tlTr, bytes: [0x54, 0x00])),
            .record(.odometer(N112Odometer(raw: 123_456, unit: .kilometres))),
            .record(.fuel(rawBars: 5)),
            .record(.raw(tag: .serviceReminder, bytes: [0x44, 0x00, 0x00])),
            .record(.raw(tag: .serviceDue, bytes: [0x53, 0x00])),
            .record(.warning(2)),
            .record(.topSpeed(kilometresPerHour: 104, ignoredByte: 0)),
        ])
    }

    @Test func updateCarriesSpeedRPMWarningAndHeartbeat() {
        var parser = N112StreamParser()
        #expect(parser.consume(MockN112Encoder.update(for: reading(speed: 0), sendsGear: false)) == [
            .record(.speed(N112Speed(raw: 0, unit: .kilometres))),
            .record(.rpm(6_150)),
            .record(.warning(2)),
            .record(.raw(tag: .heartbeat, bytes: [0x56, 0x02])),
        ])
    }

    @Test func updateLeadsWithAverageWhileMovingAndGearOnChange() {
        var parser = N112StreamParser()
        let events = parser.consume(MockN112Encoder.update(for: reading(speed: 42), sendsGear: true))
        #expect(Array(events.prefix(2)) == [
            .record(.averageSpeed(N112Speed(raw: 37, unit: .kilometres))),
            .record(.gear(3)),
        ])
    }

    @Test func neverEncodesDistanceToEmpty() {
        let bytes = MockN112Encoder.snapshot(for: reading(speed: 42)) + MockN112Encoder.update(for: reading(speed: 42), sendsGear: true)
        var parser = N112StreamParser()
        #expect(!parser.consume(bytes).contains { if case .record(.distanceToEmpty) = $0 { true } else { false } })
    }

    @Test func missingSpeedIsTheNoReadingSentinel() {
        var parser = N112StreamParser()
        let events = parser.consume(MockN112Encoder.update(for: reading(speed: 42, missing: true), sendsGear: false))
        #expect(events.contains(.record(.speed(N112Speed(raw: N112Speed.noReading, unit: .kilometres)))))
    }

    @Test(arguments: Array<UInt64>(1...40))
    func decodesThroughAwkwardChunks(seed: UInt64) {
        var pipeline = MockN112Pipeline(seed: seed)
        let telemetry = pipeline.decode(reading(speed: 42), at: startTime)
        #expect(telemetry == BikeTelemetry(
            speedKmh: 42, rpm: 6_150, gear: nil, odometerKm: 12_345.6, fuelBars: 5, fuelReadAt: startTime,
            topSpeedKmh: 104, averageSpeedKmh: 37, warningCode: 2, ridingMode: .sport, ridingModeChangedAt: startTime
        ))
    }

    @Test func holdsSpeedThroughANoReading() {
        var pipeline = MockN112Pipeline(seed: 1)
        _ = pipeline.decode(reading(speed: 58), at: startTime)
        #expect(pipeline.decode(reading(speed: 61, missing: true), at: startTime)?.speedKmh == 58)
        #expect(pipeline.decode(reading(speed: 61), at: startTime)?.speedKmh == 61)
    }

    @Test func gearIsUnknownUntilItChangesThenDecodes() {
        var pipeline = MockN112Pipeline(seed: 1)
        #expect(pipeline.decode(reading(speed: 0, gear: 0), at: startTime)?.gear == nil)
        #expect(pipeline.decode(reading(speed: 0, gear: 0), at: startTime)?.gear == nil)
        #expect(pipeline.decode(reading(speed: 0, gear: 1), at: startTime)?.gear == .engaged(1))
        #expect(pipeline.decode(reading(speed: 0, gear: 1), at: startTime)?.gear == .engaged(1))
        #expect(pipeline.decode(reading(speed: 0, gear: 0), at: startTime)?.gear == .neutral)
    }

    @Test func snapshotIsSentOncePerConnection() {
        var pipeline = MockN112Pipeline(seed: 1)
        _ = pipeline.decode(reading(speed: 0), at: startTime)
        #expect(pipeline.lastChunks.flatMap { $0 }.first == N112Tag.tlTr.rawValue)
        _ = pipeline.decode(reading(speed: 0), at: startTime)
        #expect(pipeline.lastChunks.flatMap { $0 }.first == N112Tag.speed.rawValue)
        pipeline.reset()
        _ = pipeline.decode(reading(speed: 0), at: startTime)
        #expect(pipeline.lastChunks.flatMap { $0 }.first == N112Tag.tlTr.rawValue)
    }

    @Test func fuelReadTimeStaysFromTheSnapshot() {
        var pipeline = MockN112Pipeline(seed: 1)
        _ = pipeline.decode(reading(speed: 0), at: startTime)
        #expect(pipeline.decode(reading(speed: 10), at: startTime.addingTimeInterval(60))?.fuelReadAt == startTime)
        pipeline.reset()
        let reconnected = startTime.addingTimeInterval(600)
        #expect(pipeline.decode(reading(speed: 0), at: reconnected)?.fuelReadAt == reconnected)
    }

    @Test(arguments: MockRideSimulator.unreadableFuelBytes)
    func unreadableFuelIsUnknownAndReportedOnce(raw: UInt8) {
        var pipeline = MockN112Pipeline(seed: 1)
        var unreadable = reading(speed: 0)
        unreadable.unreadableFuel = raw
        let telemetry = pipeline.decode(unreadable, at: startTime)
        #expect(telemetry?.fuelBars == nil)
        #expect(telemetry?.fuelReadAt == nil)
        #expect(pipeline.lastFuelAnomalies == [[N112Tag.fuel.rawValue, raw]])
        _ = pipeline.decode(unreadable, at: startTime.addingTimeInterval(1))
        #expect(pipeline.lastFuelAnomalies.isEmpty)
    }

    @Test func resetForgetsTheLastSpeed() {
        var pipeline = MockN112Pipeline(seed: 1)
        _ = pipeline.decode(reading(speed: 58), at: startTime)
        pipeline.reset()
        #expect(pipeline.decode(reading(speed: 61, missing: true), at: startTime) == nil)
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
