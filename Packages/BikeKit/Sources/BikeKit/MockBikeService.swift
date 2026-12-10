import Foundation

@MainActor
public final class MockBikeService: BikeTrafficLogging {
    public static let trafficInterval = 1.0

    public private(set) var status: BikeStatus
    public private(set) var isOverridden = false

    private var simulator: MockRideSimulator
    private let tickInterval: Duration
    private let clock: BikeClock
    private var simulationTask: Task<Void, Never>?
    private var continuations: [UUID: AsyncStream<BikeStatus>.Continuation] = [:]
    private let trafficBroadcaster = TrafficBroadcaster()
    private var secondsSinceTraffic = 0.0

    public init(seed: UInt64 = .random(in: .min ... .max), tickInterval: Duration = .milliseconds(250), clock: BikeClock = .system) {
        simulator = MockRideSimulator(seed: seed)
        status = simulator.status
        self.tickInterval = tickInterval
        self.clock = clock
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

    public func override(_ status: BikeStatus) {
        isOverridden = true
        publish(status)
    }

    public func resumeSimulation() {
        isOverridden = false
        publish(simulator.status)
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
        status = newStatus
        for continuation in continuations.values {
            continuation.yield(newStatus)
        }
    }
}
