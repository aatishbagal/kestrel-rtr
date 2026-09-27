import Foundation

@MainActor
public final class MockBikeService: BikeService {
    public private(set) var status: BikeStatus
    public private(set) var isOverridden = false

    private var simulator: MockRideSimulator
    private let tickInterval: Duration
    private var simulationTask: Task<Void, Never>?
    private var continuations: [UUID: AsyncStream<BikeStatus>.Continuation] = [:]

    public init(seed: UInt64 = .random(in: .min ... .max), tickInterval: Duration = .milliseconds(250)) {
        simulator = MockRideSimulator(seed: seed)
        status = simulator.status
        self.tickInterval = tickInterval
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
        simulator.advance(by: tickInterval / .seconds(1))
        publish(simulator.status)
    }

    private func publish(_ newStatus: BikeStatus) {
        guard newStatus != status else { return }
        status = newStatus
        for continuation in continuations.values {
            continuation.yield(newStatus)
        }
    }
}
