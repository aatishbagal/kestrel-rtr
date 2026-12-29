import BikeKit
import Foundation
import NavKit
import Observation
import RideActivity
import WatchLink

// Publishes the ride to the Apple Watch. The phone stays the source of truth: the state is derived from the
// bike source, the ride recording and the navigation session, and guidance is never recomputed here.
@MainActor
@Observable
final class WatchSyncService {
    struct Record: Equatable {
        var title: String
        var date: Date
        var result: WatchDelivery?
    }

    struct Inputs {
        var rideStart: Date?
        var navigationStart: Date?
        var bike: BikeStatus
        var navigation: WatchState.Navigation?
    }

    // Live speed, gear and RPM: at most twice per second.
    static let liveInterval: TimeInterval = 0.5
    // Distance changes also refresh the stored latest state, but no more often than this.
    static let contextRefreshInterval: TimeInterval = 5
    static let messageTimeout: TimeInterval = 3
    // A cue not delivered within this is dropped: a late haptic is worse than none.
    static let cueTimeout: TimeInterval = WatchCueMessage.maxAge

    private(set) var linkStatus: WatchLinkStatus
    private(set) var lastSent: Record?
    private(set) var lastCue: Record?
    private(set) var lastCommand: Record?
    private(set) var overrideState: WatchState?

    // Set by the app to speak the current instruction again; see connect(ride:navigation:bike:).
    @ObservationIgnored var repeatInstruction: () -> Void = {}
    // The navigation screen's voice, while navigation runs.
    @ObservationIgnored weak var voiceGuide: VoiceGuide?

    @ObservationIgnored let host: any WatchSessionHosting
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var sequence = 0
    @ObservationIgnored private(set) var current = WatchState.idle
    @ObservationIgnored private var hasPublished = false
    @ObservationIgnored private var lastContext: WatchState?
    @ObservationIgnored private var lastContextAt: Date?
    @ObservationIgnored private var lastLiveAt: Date?
    @ObservationIgnored private(set) var pendingLive: WatchState?
    @ObservationIgnored private var previousConnection: BikeConnectionState?
    @ObservationIgnored private var generator = WatchCueGenerator()

    init(host: any WatchSessionHosting, defaults: UserDefaults = .standard, clock: @escaping () -> Date = { .now }) {
        self.host = host
        self.defaults = defaults
        self.clock = clock
        linkStatus = host.status
        host.onStatusChange = { [weak self] status in
            self?.statusChanged(status)
        }
        host.onMessage = { [weak self] message in
            self?.received(message)
        }
    }

    func start() {
        host.activate()
    }

    var sendsRides: Bool {
        defaults.object(forKey: SettingsKeys.watchSendsRides) as? Bool ?? true
    }

    var cuesEnabled: Bool {
        defaults.object(forKey: SettingsKeys.watchHapticCues) as? Bool ?? true
    }

    private var theme: Theme {
        ThemeStore.stored(in: defaults)
    }

    private var typeface: DisplayTypeface {
        ThemeStore.storedTypeface(in: defaults)
    }

    // MARK: State

    func state(for inputs: Inputs) -> WatchState {
        guard sendsRides else { return WatchState(mode: .idle, cuesEnabled: cuesEnabled, theme: theme, typeface: typeface) }
        let isConnected = inputs.bike.connection == .connected
        let telemetry = isConnected ? inputs.bike.telemetry : nil
        let mode: WatchState.Mode
        if inputs.navigation != nil {
            mode = .navigating
        } else if inputs.rideStart != nil {
            mode = .riding
        } else {
            mode = current.mode.isRideActive || current.mode == .ended ? .ended : .idle
        }
        let isActive = mode.isRideActive
        return WatchState(
            mode: mode,
            bike: Self.link(inputs.bike.connection),
            speedKmh: isActive ? telemetry?.speedKmh : nil,
            gear: isActive ? telemetry?.gear.map(Self.gearNumber) : nil,
            rpm: isActive ? telemetry?.rpm : nil,
            rideStart: isActive ? inputs.rideStart ?? inputs.navigationStart : (mode == .ended ? current.rideStart : nil),
            navigation: mode == .navigating ? inputs.navigation : nil,
            cuesEnabled: cuesEnabled,
            theme: theme,
            typeface: typeface
        )
    }

    // Called on every refresh with the latest inputs and the guidance state behind the navigation, if any.
    func update(_ inputs: Inputs, guidance: GuidanceState? = nil, nowDistance: Double = GuidanceConfiguration.standard.maneuverNowDistance, disconnectCause: () -> (text: String?, isEndedByOwner: Bool) = { (nil, false) }, at now: Date? = nil) {
        let now = now ?? clock()
        let wasActive = current.mode.isRideActive
        publish(state(for: inputs), at: now)
        let isActive = current.mode.isRideActive
        if !isActive {
            generator.reset()
        }
        let connection = inputs.bike.connection
        if previousConnection != connection {
            let cause = disconnectCause()
            if let cue = generator.linkChanged(from: previousConnection, to: connection, isRideActive: wasActive && isActive, isEndedByOwner: cause.isEndedByOwner) {
                send(cue, cause: cause.text, at: now)
            }
            previousConnection = connection
        }
        if let guidance, current.mode == .navigating,
           let cue = generator.approaching(guidance.nextManeuver, status: guidance.status, nowDistance: nowDistance) {
            send(cue, at: now)
        }
    }

    func handle(_ event: GuidanceEvent.Kind, at now: Date? = nil) {
        guard current.mode == .navigating, let cue = generator.handle(event) else { return }
        send(cue, at: now ?? clock())
    }

    func publish(_ state: WatchState, at now: Date) {
        guard overrideState == nil else { return }
        guard !hasPublished || state.differsInDisplay(from: current) else {
            flush(at: now)
            return
        }
        var next = state
        sequence += 1
        next.sequence = sequence
        next.sentAt = now
        current = next
        hasPublished = true
        if lastContext.map(next.differsInContext(from:)) ?? true {
            sendContext(next, at: now)
            sendLive(next, at: now)
        } else {
            if next.navigation != lastContext?.navigation, let lastContextAt, now.timeIntervalSince(lastContextAt) >= Self.contextRefreshInterval {
                sendContext(next, at: now)
            }
            queueLive(next, at: now)
        }
    }

    // Sends a coalesced live update once the half-second limit allows it.
    func flush(at now: Date) {
        guard let pendingLive else { return }
        guard host.status.isReachable else {
            self.pendingLive = nil
            return
        }
        if let lastLiveAt, now.timeIntervalSince(lastLiveAt) < Self.liveInterval { return }
        sendLive(pendingLive, at: now)
    }

    private func queueLive(_ state: WatchState, at now: Date) {
        guard host.status.isReachable else {
            pendingLive = nil
            return
        }
        if let lastLiveAt, now.timeIntervalSince(lastLiveAt) < Self.liveInterval {
            pendingLive = state
        } else {
            sendLive(state, at: now)
        }
    }

    private func sendLive(_ state: WatchState, at now: Date) {
        pendingLive = nil
        guard host.status.isReachable else { return }
        lastLiveAt = now
        let title = "State: \(Self.title(of: state))"
        host.send(.state(state), timeout: Self.messageTimeout) { [weak self] result in
            self?.record(Record(title: title, date: now, result: result))
        }
    }

    // A late answer to an older send must not replace the record of a newer one.
    private func record(_ record: Record) {
        if let lastSent, lastSent.date > record.date { return }
        lastSent = record
    }

    private func sendContext(_ state: WatchState, at now: Date) {
        lastContext = state
        lastContextAt = now
        let result = host.updateContext(.state(state))
        if !host.status.isReachable {
            lastSent = Record(title: "Latest state: \(Self.title(of: state))", date: now, result: result)
        }
    }

    // MARK: Cues

    func send(_ cue: WatchCue, cause: String? = nil, isTest: Bool = false, at now: Date? = nil) {
        let now = now ?? clock()
        if !isTest {
            guard sendsRides, cuesEnabled, current.mode.isRideActive else { return }
        }
        guard host.status.isReachable else {
            lastCue = Record(title: cue.title, date: now, result: .notReachable)
            return
        }
        lastCue = Record(title: cue.title, date: now, result: nil)
        let message = WatchCueMessage(cue: cue, sentAt: now, cause: cause, isTest: isTest)
        host.send(.cue(message), timeout: Self.cueTimeout) { [weak self] result in
            guard self?.lastCue?.date == now else { return }
            self?.lastCue?.result = result
        }
    }

    // MARK: Developer

    // Sends a fixed state and holds it until resumeLiveState(), so automatic updates do not overwrite it.
    func sendTest(_ state: WatchState, at now: Date? = nil) {
        let now = now ?? clock()
        var next = state
        sequence += 1
        next.sequence = sequence
        next.sentAt = now
        overrideState = next
        lastContext = nil
        _ = host.updateContext(.state(next))
        let title = "Test state: \(Self.title(of: next))"
        guard host.status.isReachable else {
            lastSent = Record(title: title, date: now, result: .notReachable)
            return
        }
        lastSent = Record(title: title, date: now, result: nil)
        host.send(.state(next), timeout: Self.messageTimeout) { [weak self] result in
            self?.record(Record(title: title, date: now, result: result))
        }
    }

    func resumeLiveState(at now: Date? = nil) {
        overrideState = nil
        lastContext = nil
        lastLiveAt = nil
        hasPublished = false
        publish(current, at: now ?? clock())
    }

    // MARK: Incoming

    private func statusChanged(_ status: WatchLinkStatus) {
        let becameReachable = status.isReachable && !linkStatus.isReachable
        linkStatus = status
        if becameReachable, overrideState == nil, hasPublished {
            lastContext = nil
            lastLiveAt = nil
            hasPublished = false
            publish(current, at: clock())
        }
    }

    func received(_ message: WatchMessage, at now: Date? = nil) {
        guard case .command(let command) = message else { return }
        switch command.command {
        case .repeatInstruction:
            lastCommand = Record(title: "Repeat instruction", date: now ?? clock(), result: .delivered)
            repeatInstruction()
        }
    }

    // MARK: Helpers

    static func link(_ connection: BikeConnectionState) -> WatchState.BikeLink {
        switch connection {
        case .connected: .connected
        case .connecting: .connecting
        case .disconnected: .disconnected
        }
    }

    static func gearNumber(_ gear: BikeGear) -> Int {
        switch gear {
        case .neutral: WatchState.neutralGear
        case .engaged(let number): number
        }
    }

    static func title(of state: WatchState) -> String {
        switch state.mode {
        case .idle: "idle"
        case .ended: "ride ended"
        case .riding: "riding, \(WatchPresentation.connectionText(state.bike).lowercased())"
        case .navigating:
            if let navigation = state.navigation {
                "navigating, \(navigation.arrow?.rawValue ?? "unknown arrow"), \(Int(navigation.distanceToManeuver)) m"
            } else {
                "navigating"
            }
        }
    }
}
