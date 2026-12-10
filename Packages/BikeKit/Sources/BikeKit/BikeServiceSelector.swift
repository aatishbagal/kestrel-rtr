import BikeProtocol
import Foundation
import Observation

public enum BikeSource: String, CaseIterable, Hashable, Sendable, Identifiable {
    case mock
    case real

    public var id: Self { self }

    public var title: String {
        switch self {
        case .mock: "Mock"
        case .real: "Real bike"
        }
    }
}

// Forwards to the mock or the real service so every consumer reads one BikeService. Switching stops the
// old source and starts the new one; consumers see the new source's status straight away.
@MainActor
@Observable
public final class BikeServiceSelector<Mock: BikeTrafficLogging, Real: BikeTrafficLogging>: BikeTrafficLogging {
    public let mock: Mock
    public let real: Real
    public private(set) var source: BikeSource
    public private(set) var status: BikeStatus

    @ObservationIgnored private let statusBroadcaster = StatusBroadcaster()
    @ObservationIgnored private let trafficBroadcaster = TrafficBroadcaster()
    @ObservationIgnored private var forwarding: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false

    public init(mock: Mock, real: Real, source: BikeSource) {
        self.mock = mock
        self.real = real
        self.source = source
        status = source == .mock ? mock.status : real.status
    }

    public var current: any BikeTrafficLogging {
        source == .mock ? mock : real
    }

    public func statusUpdates() -> AsyncStream<BikeStatus> {
        statusBroadcaster.updates(startingWith: status)
    }

    public func trafficUpdates() -> AsyncStream<BikeTrafficEntry> {
        trafficBroadcaster.updates()
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        current.start()
        follow(current)
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        forwarding?.cancel()
        forwarding = nil
        if let real = current as? BLEBikeService, let cause = real.stopEndingConnection() {
            trafficBroadcaster.send(BikeTrafficEntry(direction: .event, note: cause.note, origin: .realBike))
        } else {
            current.stop()
        }
    }

    public func select(_ newSource: BikeSource) {
        guard newSource != source else { return }
        let wasRunning = isRunning
        stop()
        source = newSource
        trafficBroadcaster.send(BikeTrafficEntry(direction: .event, note: "Source switched to \(newSource.title)", origin: newSource == .mock ? .mock : .realBike))
        publish(current.status)
        if wasRunning {
            start()
        }
    }

    private func follow(_ service: any BikeTrafficLogging) {
        let statuses = service.statusUpdates()
        let traffic = service.trafficUpdates()
        let statusTask = Task { [weak self] in
            for await update in statuses {
                guard !Task.isCancelled else { return }
                self?.publish(update)
            }
        }
        let trafficTask = Task { [weak self] in
            for await entry in traffic {
                guard !Task.isCancelled else { return }
                self?.trafficBroadcaster.send(entry)
            }
        }
        forwarding = Task {
            await withTaskCancellationHandler {
                await statusTask.value
                await trafficTask.value
            } onCancel: {
                statusTask.cancel()
                trafficTask.cancel()
            }
        }
    }

    private func publish(_ newStatus: BikeStatus) {
        guard newStatus != status else { return }
        status = newStatus
        statusBroadcaster.send(newStatus)
    }
}

// The rider name goes to whichever source is selected: the mock only logs it; the real bike gets one M write.
extension BikeServiceSelector where Mock == MockBikeService, Real == BLEBikeService {
    public var riderNameRefusal: BikeWriteError? {
        source == .mock ? mock.riderNameRefusal : real.riderNameRefusal
    }

    public var lastRiderNameSentAt: Date? {
        source == .mock ? mock.lastRiderNameSentAt : real.lastRiderNameSentAt
    }

    public func sendRiderName(_ name: RiderName) throws(BikeWriteError) {
        switch source {
        case .mock: try mock.sendRiderName(name)
        case .real: try real.sendRiderName(name)
        }
    }

    // The Developer screen's phone status test: the mock only logs it; the real bike gets one X write.
    public var phoneStatusTestRefusal: BikeWriteError? {
        source == .mock ? mock.phoneStatusTestRefusal : real.phoneStatusTestRefusal
    }

    public func sendPhoneStatusTest(_ status: PhoneStatus) throws(BikeWriteError) {
        switch source {
        case .mock: try mock.sendPhoneStatusTest(status)
        case .real: try real.sendPhoneStatusTest(status)
        }
    }

    public func currentPhoneNetworkClass() -> PhoneNetworkClass {
        source == .mock ? mock.currentPhoneNetworkClass() : real.currentPhoneNetworkClass()
    }
}
