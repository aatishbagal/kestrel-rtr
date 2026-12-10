import BikeKit
import BikeProtocol
import Foundation
import Observation
import UIKit

// The Developer screen's traffic log. It records whatever the selected bike source reports: synthetic
// 5501 chunks from the mock, or real notifications, reads and events from the read-only Bluetooth trial.
// The manual sender and cluster tests only ever reach the mock and this log.
@MainActor
@Observable
final class PacketCapture {
    nonisolated enum Direction: String, Codable, Sendable {
        case sent
        case received
        case event
    }

    nonisolated enum Origin: String, Codable, Sendable {
        case mock
        case realBike
    }

    nonisolated struct Entry: Identifiable, Hashable, Sendable {
        let id: Int
        let date: Date
        let direction: Direction
        let packet: Packet?
        var rawBytes: [UInt8]? = nil
        let note: String
        var origin = Origin.mock
        var isIdentifying = false
        var maskedOffsets: Set<Int> = []
        var marker: OwnerMarker?

        var bytes: [UInt8]? {
            packet?.bytes ?? rawBytes
        }

        var isSynthetic: Bool {
            origin == .mock
        }
    }

    struct TestRun: Hashable {
        let test: ClusterTest
        let stepCount: Int
        var index: Int
        var step: ClusterTest.Step
        var isFinished = false
    }

    static let entryLimit = 10_000
    // Entries from the bike source reach the list at most this often, in one change, so the Developer screen
    // redraws a few times a second rather than once per entry. Times, order and sequence numbers are kept.
    static let flushInterval = Duration.milliseconds(250)

    private(set) var entries: [Entry] = []
    private(set) var bikeStatus: BikeStatus
    private(set) var isOverridingBike = false
    private(set) var testRun: TestRun?

    @ObservationIgnored private let source: any BikeTrafficLogging
    @ObservationIgnored private let mock: MockBikeService
    @ObservationIgnored private let isMockActive: () -> Bool
    @ObservationIgnored private var captureTask: Task<Void, Never>?
    @ObservationIgnored private var testTask: Task<Void, Never>?
    @ObservationIgnored private var nextID = 0
    @ObservationIgnored private var pending: [Entry] = []
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    // How many batches have reached the list: each is one change the Developer screen redraws for.
    @ObservationIgnored private(set) var batchCount = 0

    init(source: any BikeTrafficLogging, mock: MockBikeService, isMockActive: @escaping () -> Bool) {
        self.source = source
        self.mock = mock
        self.isMockActive = isMockActive
        bikeStatus = source.status
        isOverridingBike = mock.isOverridden
    }

    convenience init(bikeService: MockBikeService) {
        self.init(source: bikeService, mock: bikeService, isMockActive: { true })
    }

    // The manual sender and cluster tests only make sense against the mock.
    var canUseMockTools: Bool {
        isMockActive()
    }

    private var currentOrigin: Origin {
        isMockActive() ? .mock : .realBike
    }

    var isTestRunning: Bool {
        testRun.map { !$0.isFinished } ?? false
    }

    // Starts on the first visit to the Developer screen and keeps capturing for the rest of the session.
    func start() {
        guard captureTask == nil else { return }
        captureTask = Task { [weak self] in
            guard let self else { return }
            async let status: Void = followBikeStatus()
            async let traffic: Void = followTraffic()
            _ = await (status, traffic)
        }
    }

    func stop() {
        captureTask?.cancel()
        captureTask = nil
    }

    func send(_ packets: [Packet], note: String) {
        guard canUseMockTools else { return }
        for packet in packets {
            log(.sent, packet: packet, note: note)
        }
    }

    func overrideBike(with message: TelemetryMessage) {
        guard canUseMockTools else { return }
        let gear: BikeGear = message.gear == TelemetryMessage.neutral ? .neutral : .engaged(Int(message.gear))
        let telemetry = BikeTelemetry(speedKmh: Int(message.speedKmh), rpm: Int(message.rpm), gear: gear)
        mock.override(BikeStatus(connection: .connected, telemetry: telemetry))
        isOverridingBike = mock.isOverridden
        log(.event, note: "Mock bike overridden: \(Self.describe(message))")
        apply(source.status)
    }

    func resumeSimulation() {
        mock.resumeSimulation()
        isOverridingBike = mock.isOverridden
        log(.event, note: "Mock bike simulation resumed")
        apply(source.status)
    }

    func clear() {
        flushPendingEntries()
        entries.removeAll()
    }

    // Moves the entries waiting for the next batch into the list straight away, for an export.
    func flushPendingEntries() {
        flushTask?.cancel()
        flushTask = nil
        guard !pending.isEmpty else { return }
        let batch = pending
        pending = []
        entries.append(contentsOf: batch)
        batchCount += 1
        trimToLimit()
    }

    // Everything recorded so far, including the batch not yet shown.
    var allEntries: [Entry] {
        entries + pending
    }

    func run(_ test: ClusterTest, hold: Duration, at date: Date = .now) {
        stopTest()
        guard canUseMockTools else { return }
        let steps = test.steps(at: date)
        guard let first = steps.first else { return }
        testRun = TestRun(test: test, stepCount: steps.count, index: 0, step: first)
        log(.event, note: "\(test.title) started: \(steps.count) steps")
        UIApplication.shared.isIdleTimerDisabled = true
        testTask = Task { [weak self] in
            for (index, step) in steps.enumerated() {
                guard !Task.isCancelled, let self else { return }
                testRun?.index = index
                testRun?.step = step
                let parts = step.packets.count
                for (part, packet) in step.packets.enumerated() {
                    let suffix = parts > 1 ? " (part \(part + 1) of \(parts))" : ""
                    log(.sent, packet: packet, note: "\(test.title) \(index + 1)/\(steps.count): \(step.detail)\(suffix)")
                }
                try? await Task.sleep(for: hold)
            }
            guard !Task.isCancelled else { return }
            self?.finishTest()
        }
    }

    func stopTest() {
        guard let testTask else { return }
        testTask.cancel()
        self.testTask = nil
        if let testRun, !testRun.isFinished {
            log(.event, note: "\(testRun.test.title) stopped at step \(testRun.index + 1) of \(testRun.stepCount)")
        }
        testRun = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func finishTest() {
        testTask = nil
        guard let run = testRun else { return }
        testRun?.isFinished = true
        log(.event, note: "\(run.test.title) finished: \(run.stepCount) steps logged")
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func followBikeStatus() async {
        for await update in source.statusUpdates() {
            apply(update)
        }
    }

    private func followTraffic() async {
        for await entry in source.trafficUpdates() {
            record(entry)
        }
    }

    func record(_ entry: BikeTrafficEntry) {
        let direction: Direction = switch entry.direction {
        case .sent: .sent
        case .received: .received
        case .event: .event
        }
        pending.append(Entry(
            id: nextID,
            date: entry.date,
            direction: direction,
            packet: nil,
            rawBytes: entry.bytes,
            note: entry.note,
            origin: entry.origin == .mock ? .mock : .realBike,
            isIdentifying: entry.isIdentifying,
            maskedOffsets: entry.maskedOffsets,
            marker: entry.marker
        ))
        nextID += 1
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: Self.flushInterval)
            guard !Task.isCancelled else { return }
            self?.flushTask = nil
            self?.flushPendingEntries()
        }
    }

    private func apply(_ update: BikeStatus) {
        isOverridingBike = mock.isOverridden
        if update.connection != bikeStatus.connection {
            let name = currentOrigin == .mock ? "Mock bike" : "Real bike"
            log(.event, note: "\(name) \(Self.describe(update.connection).lowercased())")
        }
        bikeStatus = update
    }

    private func log(_ direction: Direction, packet: Packet? = nil, note: String) {
        append(Entry(id: nextID, date: .now, direction: direction, packet: packet, note: note, origin: currentOrigin))
    }

    // Kestrel's own lines go in at once, after any waiting batch, so sequence numbers stay in order.
    private func append(_ entry: Entry) {
        flushPendingEntries()
        entries.append(entry)
        nextID += 1
        trimToLimit()
    }

    private func trimToLimit() {
        if entries.count > Self.entryLimit {
            entries.removeFirst(entries.count - Self.entryLimit)
        }
    }
}

extension PacketCapture {
    static func describe(_ connection: BikeConnectionState) -> String {
        switch connection {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        }
    }

    static func describe(_ message: TelemetryMessage) -> String {
        let gear = message.gear == TelemetryMessage.neutral ? "N" : "\(message.gear)"
        return "\(message.speedKmh) km/h, \(message.rpm) rpm, gear \(gear)"
    }

    static func describe(_ packet: Packet) -> String {
        let id = Packet.byteHex(packet.dataID)
        switch packet.kind {
        case .phoneStatus:
            guard let message = PhoneStatusMessage(packet) else { break }
            return "Phone status \(id): network byte \(Packet.byteHex(message.networkType)), signal \(message.signalBars), battery \(message.batteryBars)"
        case .navigation:
            guard let message = NavigationMessage(packet) else { break }
            return "Navigation \(id): pictogram \(message.pictogramID) (\(Packet.byteHex(message.pictogramID))), \(message.distanceToTurnMetres) m to turn"
        case .text:
            guard let part = TextRowMessage.Part(packet) else { break }
            return "Text \(id): part \(part.index + 1) of \(part.count), \(part.bytes.count) bytes"
        case .telemetry:
            guard let message = TelemetryMessage(packet) else { break }
            return "Telemetry \(id): \(describe(message))"
        case .unknown:
            break
        }
        return "Data ID \(id)"
    }
}
