import BikeProtocol
import Foundation

@MainActor
public final class MockBikeService: BikeTrafficLogging {
    public static let trafficInterval = 1.0

    public private(set) var status: BikeStatus
    public private(set) var isOverridden = false
    public private(set) var lastRiderNameSentAt: Date?
    public private(set) var lastPhoneStatusTestAt: Date?

    private var simulator: MockRideSimulator
    private let tickInterval: Duration
    private let clock: BikeClock
    private var simulationTask: Task<Void, Never>?
    private var continuations: [UUID: AsyncStream<BikeStatus>.Continuation] = [:]
    private let trafficBroadcaster = TrafficBroadcaster()
    private var secondsSinceTraffic = 0.0
    private let defaults: UserDefaults
    private let phoneStatusSettings: ClusterPhoneStatusSettings
    private let phoneNetwork: (any PhoneNetworkReading)?

    public init(
        seed: UInt64 = .random(in: .min ... .max),
        behaviour: MockBikeBehaviour = .automatic,
        tickInterval: Duration = .milliseconds(250),
        clock: BikeClock = .system,
        defaults: UserDefaults = .standard,
        phoneStatusSettings: ClusterPhoneStatusSettings = .standard,
        phoneNetwork: (any PhoneNetworkReading)? = nil
    ) {
        simulator = MockRideSimulator(seed: seed, behaviour: behaviour)
        status = simulator.status
        self.tickInterval = tickInterval
        self.clock = clock
        self.defaults = defaults
        self.phoneStatusSettings = phoneStatusSettings
        self.phoneNetwork = phoneNetwork
    }

    public convenience init(status: BikeStatus) {
        self.init()
        override(status)
    }

    public func statusUpdates() -> AsyncStream<BikeStatus> {
        let (stream, continuation) = AsyncStream.makeStream(of: BikeStatus.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.continuations[id] = nil
            }
        }
        continuation.yield(status)
        return stream
    }

    public func trafficUpdates() -> AsyncStream<BikeTrafficEntry> {
        trafficBroadcaster.updates()
    }

    public func start() {
        guard simulationTask == nil else { return }
        let interval = tickInterval
        simulationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                self?.tick()
            }
        }
    }

    public func stop() {
        simulationTask?.cancel()
        simulationTask = nil
        simulator.restart()
        if !isOverridden {
            publish(simulator.status)
        }
    }

    // Only with the onRequest behaviour; the automatic mock rides on its own.
    public func setRiding(_ isRiding: Bool) {
        simulator.setRideRequested(isRiding)
    }

    public func override(_ status: BikeStatus) {
        isOverridden = true
        publish(status)
    }

    public func resumeSimulation() {
        isOverridden = false
        publish(simulator.status)
    }

    // The Settings screen's rider name in demo mode: the same checks and the same masked log line as the real
    // bike, but nothing is written anywhere. There is no transport here.
    public var riderNameRefusal: BikeWriteError? {
        guard status.connection == .connected else { return .notConnected }
        guard status.telemetry != nil else { return .notLive }
        guard !RiderNameSend.isCoolingDown(lastSentAt: lastRiderNameSentAt, now: clock.now()) else { return .tooSoon }
        return nil
    }

    public func sendRiderName(_ name: RiderName) throws(BikeWriteError) {
        let now = clock.now()
        if let refusal = riderNameRefusal {
            trafficBroadcaster.send(BikeTrafficEntry(date: now, direction: .event, note: RiderNameSend.refusedNote(name, refusal), origin: .mock))
            throw refusal
        }
        lastRiderNameSentAt = now
        let record = BikeWriteRecord.riderNameSetting(name)
        trafficBroadcaster.send(BikeTrafficEntry(date: now, direction: .sent, bytes: record.loggedBytes, note: RiderNameSend.mockNote(name), origin: .mock, maskedOffsets: record.maskedOffsets))
    }

    // The Developer screen's phone status test in demo mode: the same checks and the same log line as the
    // real bike, but nothing is written anywhere.
    public var phoneStatusTestRefusal: BikeWriteError? {
        guard status.connection == .connected else { return .notConnected }
        guard status.telemetry != nil else { return .notLive }
        guard !PhoneStatusTest.isTooSoon(lastSentAt: lastPhoneStatusTestAt, now: clock.now()) else { return .phoneStatusTooSoon }
        return nil
    }

    public func sendPhoneStatusTest(_ phoneStatus: PhoneStatus) throws(BikeWriteError) {
        let now = clock.now()
        if let refusal = phoneStatusTestRefusal {
            trafficBroadcaster.send(BikeTrafficEntry(date: now, direction: .event, note: PhoneStatusTest.refusedNote(phoneStatus, refusal), origin: .mock))
            throw refusal
        }
        lastPhoneStatusTestAt = now
        trafficBroadcaster.send(BikeTrafficEntry(date: now, direction: .sent, bytes: phoneStatus.bytes, note: PhoneStatusTest.mockNote(phoneStatus), origin: .mock))
    }

    public func resolvedPhoneStatus() -> ResolvedPhoneStatus {
        phoneStatusSettings.resolve(in: defaults, network: phoneNetwork)
    }

    public func currentPhoneNetworkClass() -> PhoneNetworkClass {
        phoneStatusSettings.currentNetworkClass(in: defaults, network: phoneNetwork)
    }

    // Once per simulated connection, the X a real bike's opening sequence would get, so the settings can be
    // tried at home. Reads the phone's network only when the setting is Automatic.
    private func logPhoneStatusForConnection(at date: Date) {
        let resolved = resolvedPhoneStatus()
        trafficBroadcaster.send(BikeTrafficEntry(date: date, direction: .event, bytes: resolved.status.bytes, note: "Opening sequence phone status: \(resolved.logText). Mock bike: nothing was sent.", origin: .mock))
    }

    func tick() {
        guard !isOverridden else { return }
        let seconds = tickInterval / .seconds(1)
        let now = clock.now()
        simulator.advance(by: seconds, at: now)
        publish(simulator.status)
        logTraffic(after: seconds)
        for bytes in simulator.lastFuelAnomalies {
            trafficBroadcaster.send(BikeTrafficEntry(date: now, direction: .event, bytes: bytes, note: N112TelemetryAccumulator.fuelAnomalyNote, origin: .mock))
        }
    }

    // One tick's chunks about once a second, so the log shows records split across notifications
    // without filling up at the simulation rate.
    private func logTraffic(after seconds: Double) {
        secondsSinceTraffic += seconds
        let chunks = simulator.lastChunks
        guard secondsSinceTraffic >= Self.trafficInterval, !chunks.isEmpty else { return }
        secondsSinceTraffic = 0
        let now = clock.now()
        for chunk in chunks {
            trafficBroadcaster.send(BikeTrafficEntry(date: now, direction: .received, bytes: chunk, note: "Synthetic 5501 notification, \(chunk.count) bytes", origin: .mock))
        }
    }

    private func publish(_ newStatus: BikeStatus) {
        guard newStatus != status else { return }
        let connects = newStatus.connection == .connected && status.connection != .connected
        status = newStatus
        if connects {
            logPhoneStatusForConnection(at: clock.now())
        }
        for continuation in continuations.values {
            continuation.yield(newStatus)
        }
    }
}
