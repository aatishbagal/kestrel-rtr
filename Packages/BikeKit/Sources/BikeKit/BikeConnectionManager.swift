import Foundation
import Observation

public enum BikeConnectionStep: String, Hashable, Sendable, Codable {
    case connect
    case discovery
    case notify
    case openingSequence

    public var title: String {
        switch self {
        case .connect: "Connecting"
        case .discovery: "Discovering services"
        case .notify: "Enabling notify on 5501"
        case .openingSequence: "Opening sequence"
        }
    }
}

public enum BikeConnectionManagerState: Hashable, Sendable {
    case unpaired
    case demoData
    case automaticOff
    case bluetoothOff
    case bluetoothUnauthorized
    case bluetoothUnavailable
    case waitingForBike
    case linking
    case discovering
    case enablingNotify
    case startingStream
    case connectedNoData
    case live
    // The link ended after the stream was up. A CBError 6 timeout is the expected ignition-off ending.
    case bikeOff(since: Date, cause: String, isIgnitionOff: Bool)
    case failed(reason: String, step: BikeConnectionStep)
    case pausedByOwner

    public var summary: String {
        switch self {
        case .unpaired: "unpaired"
        case .demoData: "demo data"
        case .automaticOff: "connect automatically off"
        case .bluetoothOff: "Bluetooth off"
        case .bluetoothUnauthorized: "Bluetooth not allowed"
        case .bluetoothUnavailable: "Bluetooth unavailable"
        case .waitingForBike: "waiting for the bike"
        case .linking: "linking"
        case .discovering: "discovering"
        case .enablingNotify: "enabling notify"
        case .startingStream: "starting the stream"
        case .connectedNoData: "connected, no data"
        case .live: "live"
        case .bikeOff(_, _, let isIgnitionOff): isIgnitionOff ? "bike off" : "bike disconnected"
        case .failed(let reason, let step): "failed at \(step.title.lowercased()): \(BLEBikeService.withoutFinalPeriod(reason))"
        case .pausedByOwner: "paused by you"
        }
    }

    public var isConnected: Bool {
        switch self {
        case .startingStream, .connectedNoData, .live: true
        default: false
        }
    }

    public var isConnecting: Bool {
        switch self {
        case .linking, .discovering, .enablingNotify: true
        default: false
        }
    }
}

public enum BikePairingState: Hashable, Sendable {
    case searching
    case connecting
    case settingUp
    case sendingOpeningSequence
    case paired
    case failed(String)

    public var isConnecting: Bool {
        switch self {
        case .connecting, .settingUp, .sendingOpeningSequence: true
        case .searching, .paired, .failed: false
        }
    }
}

// The app's foreground state, fed in by the app from its scene phase. The iOS pairing pop-up makes the app
// inactive while it is open.
public enum BikeAppActivity: Hashable, Sendable {
    case active
    case inactive
    case background
}

public struct BikeConnectionSettings: Sendable {
    public let pairedKey: String
    public let connectsAutomaticallyKey: String
    public let sequenceRanOnLinkKey: String

    public init(pairedKey: String, connectsAutomaticallyKey: String, sequenceRanOnLinkKey: String) {
        self.pairedKey = pairedKey
        self.connectsAutomaticallyKey = connectsAutomaticallyKey
        self.sequenceRanOnLinkKey = sequenceRanOnLinkKey
    }

    public static let standard = BikeConnectionSettings(
        pairedKey: "bike.real.paired",
        connectsAutomaticallyKey: "bike.real.connectAutomatically",
        sequenceRanOnLinkKey: "bike.real.openingSequenceRanOnLink"
    )
}

// Owns the lifecycle of the paired bike. It keeps at most one pending connection request with iOS, issued
// only when the bike is paired, Connect automatically is on, the real source is selected and Bluetooth is
// on, and re-issued only after a disconnect and the minimum delay. Every connection it makes runs the
// opening sequence once. A refused connect, a failed discovery, notify or sequence write stops it until the
// owner acts. All Bluetooth work and every write go through BLEBikeService.
@MainActor
@Observable
public final class BikeConnectionManager {
    nonisolated public static let notifyTimeout = Duration.seconds(20)
    // From link up, once the app went inactive during setup or the pairing line was shown, and always when
    // pairing: iOS shows its passkey pop-up while notify on 5501 is being enabled on a new bond.
    nonisolated public static let pairingNotifyTimeout = Duration.seconds(60)
    nonisolated public static let pairingPromptDelay = Duration.seconds(3)
    nonisolated public static let pairingPromptText = "Complete the pairing process"
    nonisolated public static let noDataTimeout = Duration.seconds(5)
    nonisolated public static let minimumReconnectDelay = Duration.seconds(5)
    nonisolated public static let historyLimit = 500

    public struct StateChange: Hashable, Sendable {
        public let date: Date
        public let state: BikeConnectionManagerState
        public let cause: String
    }

    public struct ConnectionTiming: Hashable, Sendable, Identifiable {
        public enum Kind: String, Hashable, Sendable, Codable {
            case automatic
            case pairing
            case restored
            case manual
        }

        public let id: Int
        public let kind: Kind
        public let requestedAt: Date
        public internal(set) var linkedAt: Date?
        public internal(set) var discoveredAt: Date?
        public internal(set) var notifyAt: Date?
        public internal(set) var startSentAt: Date?
        public internal(set) var firstRecordAt: Date?
        public internal(set) var lastRecordAt: Date?
        public internal(set) var endedAt: Date?
        public internal(set) var endNote: String?
    }

    private struct Failure: Hashable {
        let reason: String
        let step: BikeConnectionStep
    }

    private struct LinkEnd: Hashable {
        let date: Date
        let note: String
        let isIgnitionOff: Bool
    }

    private enum Link: Hashable {
        case linking
        case discovering
        case enablingNotify
        case startingStream
        case noData
        case live
    }

    public let service: BLEBikeService
    public private(set) var state: BikeConnectionManagerState
    public private(set) var pairing: BikePairingState?
    public private(set) var history: [StateChange] = []
    public private(set) var timings: [ConnectionTiming] = []
    // True while setup waits for notify on 5501 and iOS may be showing its pairing pop-up.
    public private(set) var showsPairingPrompt = false

    @ObservationIgnored public var onSelectSource: ((BikeSource) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let settings: BikeConnectionSettings
    @ObservationIgnored private let clock: BikeClock
    @ObservationIgnored private var isRealSource: Bool
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var isPausedByOwner = false
    @ObservationIgnored private var failure: Failure?
    @ObservationIgnored private var lastEnd: LinkEnd?
    @ObservationIgnored private var link: Link?
    @ObservationIgnored private var notBefore: Date?
    @ObservationIgnored private var restored: [BikeRestoredPeripheral]?
    @ObservationIgnored private var startedServiceForPairing = false
    @ObservationIgnored private var reissueTask: Task<Void, Never>?
    @ObservationIgnored private var noDataTask: Task<Void, Never>?
    @ObservationIgnored private var pairingPromptTask: Task<Void, Never>?
    @ObservationIgnored private var appActivity = BikeAppActivity.active
    @ObservationIgnored private var nextTimingID = 1

    public init(
        service: BLEBikeService,
        source: BikeSource,
        defaults: UserDefaults = .standard,
        settings: BikeConnectionSettings = .standard,
        clock: BikeClock = .system
    ) {
        self.service = service
        self.defaults = defaults
        self.settings = settings
        self.clock = clock
        isRealSource = source == .real
        state = .unpaired
        state = computeState()
        service.linkObserver = { [weak self] event in
            self?.handle(event)
        }
    }

    public var isPaired: Bool {
        defaults.bool(forKey: settings.pairedKey) && service.rememberedPeripheral != nil
    }

    public var connectsAutomatically: Bool {
        defaults.object(forKey: settings.connectsAutomaticallyKey) as? Bool ?? true
    }

    public var hasPendingRequest: Bool {
        service.phase == .waitingForBike
    }

    // A notice only: a stall never disconnects or resends anything.
    public var isStreamStalled: Bool {
        state == .live && service.streamHealth?.isStalled == true
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true
        refresh("Kestrel started", recordingUnchanged: true)
        evaluate()
    }

    public func sourceChanged(to source: BikeSource) {
        let isReal = source == .real
        guard isReal != isRealSource else { return }
        isRealSource = isReal
        if !isReal {
            cancelTimers()
            restored = nil
            link = nil
        }
        refresh("Source switched to \(source.title)")
        if isReal, service.radioState == .unsupported {
            service.log(.event, "Bluetooth is unavailable on this device: switching to demo data")
            onSelectSource?(.mock)
            return
        }
        evaluate()
    }

    public func appActivityChanged(_ activity: BikeAppActivity) {
        guard activity != appActivity else { return }
        appActivity = activity
        if activity != .active, isSettingUp {
            showPairingPrompt(because: "the app became inactive during setup")
        }
    }

    public func connectsAutomaticallyChanged() {
        if connectsAutomatically {
            failure = nil
            isPausedByOwner = false
            refresh("Connect automatically turned on")
            evaluate()
        } else {
            cancelTimers()
            if service.phase != .idle, service.connectionMode == .automatic {
                service.end(.automaticConnectingTurnedOff)
            }
            refresh("Connect automatically turned off")
        }
    }

    public func retry() {
        guard failure != nil else { return }
        failure = nil
        notBefore = nil
        refresh("Retry pressed")
        evaluate()
    }

    public func resume() {
        guard isPausedByOwner else { return }
        isPausedByOwner = false
        notBefore = nil
        refresh("Reconnect pressed")
        evaluate()
    }

    public func forget() {
        cancelTimers()
        if service.phase != .idle {
            service.end(.bikeForgotten)
        }
        service.forgetRemembered()
        defaults.set(false, forKey: settings.pairedKey)
        defaults.set(false, forKey: settings.sequenceRanOnLinkKey)
        failure = nil
        isPausedByOwner = false
        lastEnd = nil
        notBefore = nil
        refresh("Bike forgotten")
        if isRealSource {
            onSelectSource?(.mock)
        }
    }

    // MARK: Pairing

    public func startPairing() {
        guard pairing == nil else { return }
        cancelTimers()
        restored = nil
        pairing = .searching
        if service.phase != .idle {
            service.end(.pairingStarted)
        }
        if !service.isActive {
            service.start()
            startedServiceForPairing = true
        }
        service.log(.event, "Pairing started")
        refresh("Pairing started")
        if service.radioState == .poweredOn {
            service.scan()
        }
    }

    public func scanForPairing() {
        guard pairing == .searching || isPairingFailed else { return }
        pairing = .searching
        service.scan()
    }

    public func pair(with advertisement: BikeAdvertisement) {
        guard pairing == .searching || isPairingFailed else { return }
        guard service.connectForPairing(to: advertisement) else {
            pairing = .failed(service.failure ?? "Could not connect to that bike. Scan again.")
            return
        }
        pairing = .connecting
        link = .linking
        beginTiming(.pairing)
        refresh("Pairing: connecting to \(advertisement.maskedName)")
    }

    // Closes the pairing sheet. A pairing still under way is cancelled; a finished one keeps its connection.
    public func endPairing() {
        guard let current = pairing else { return }
        service.stopScan()
        if current != .paired, service.connectionMode == .pairing {
            service.end(.pairingCancelled)
        }
        pairing = nil
        if startedServiceForPairing, !isRealSource {
            service.stop()
        }
        startedServiceForPairing = false
        service.log(.event, current == .paired ? "Pairing finished" : "Pairing closed without pairing")
        refresh(current == .paired ? "Pairing finished" : "Pairing closed")
        evaluate()
    }

    private var isPairingFailed: Bool {
        if case .failed = pairing { true } else { false }
    }

    private func completePairing() {
        guard let id = service.peripheral else { return }
        service.remember(id)
        defaults.set(true, forKey: settings.pairedKey)
        defaults.set(true, forKey: settings.connectsAutomaticallyKey)
        failure = nil
        isPausedByOwner = false
        lastEnd = nil
        service.adoptPairingConnection()
        pairing = .paired
        service.log(.event, "Pairing: the bike is paired and remembered on this phone only")
        if !isRealSource {
            isRealSource = true
            onSelectSource?(.real)
        }
        startedServiceForPairing = false
        refresh("Paired")
    }

    // MARK: Events from the service

    private func handle(_ event: BLEBikeService.LinkEvent) {
        switch event {
        case .radioChanged(let radio):
            if radio == .unsupported, isRealSource {
                service.log(.event, "Bluetooth is unavailable on this device: switching to demo data")
                onSelectSource?(.mock)
            }
            if pairing == .searching, radio == .poweredOn, !service.isScanning, service.advertisements.isEmpty {
                service.scan()
            }
            refresh("Bluetooth \(BLEBikeService.describe(radio).lowercased())")
            evaluate()

        case .restored(let peripherals):
            restored = peripherals
            evaluate()

        case .connectRequested:
            beginTiming(.manual)

        case .linked(let date):
            link = .discovering
            updateTiming { $0.linkedAt = date }
            if pairing?.isConnecting == true {
                pairing = .settingUp
            }
            refresh("Link up")
            if appActivity != .active {
                showPairingPrompt(because: "the app was inactive when the link came up")
            }

        case .discovered(let date):
            link = .enablingNotify
            updateTiming { $0.discoveredAt = date }
            refresh("Services discovered")
            schedulePairingPrompt()

        case .notifyEnabled(let date, let runsOpeningSequence):
            hidePairingPrompt()
            link = .startingStream
            updateTiming { $0.notifyAt = date }
            if pairing?.isConnecting == true {
                pairing = .sendingOpeningSequence
            }
            // The bike sends nothing until START. A restored link whose sequence already ran should be streaming,
            // so its no-data timer starts now; otherwise it starts when START is written.
            let isManual = service.connectionMode == .manual
            if !runsOpeningSequence, !isManual {
                scheduleNoDataNotice(after: .notify)
            }
            refresh(Self.notifyCause(runsOpeningSequence: runsOpeningSequence, isManual: isManual))

        case .openingSequenceStarted:
            defaults.set(true, forKey: settings.sequenceRanOnLinkKey)

        case .startSent(let date):
            updateTiming { $0.startSentAt = date }
            scheduleNoDataNotice(after: service.isOpeningSequenceActive ? .openingSequence : .start)

        case .openingSequenceFinished:
            if service.connectionMode == .pairing, pairing == .sendingOpeningSequence {
                completePairing()
            }

        case .openingSequenceFailed(let reason):
            guard let mode = service.connectionMode, mode != .manual else { return }
            failure = Failure(reason: "The opening sequence stopped: \(reason)", step: .openingSequence)
            if mode == .pairing {
                pairing = .failed("The opening sequence stopped: \(BLEBikeService.withoutFinalPeriod(reason)).")
            }
            service.end(.setupFailed("opening sequence stopped, \(BLEBikeService.withoutFinalPeriod(reason))"))

        case .firstRecord(let date):
            noDataTask?.cancel()
            noDataTask = nil
            link = .live
            lastEnd = nil
            updateTiming { $0.firstRecordAt = date }
            refresh("First record received")

        case .ended(let cause, let mode, let phase, let date, let lastRecordAt):
            ended(cause, mode: mode, phase: phase, at: date, lastRecordAt: lastRecordAt)
        }
    }

    private func ended(_ cause: BikeDisconnectCause, mode: BLEBikeService.ConnectionMode, phase: BLEBikeService.Phase, at date: Date, lastRecordAt: Date?) {
        link = nil
        hidePairingPrompt()
        noDataTask?.cancel()
        noDataTask = nil
        defaults.set(false, forKey: settings.sequenceRanOnLinkKey)
        updateTiming {
            $0.lastRecordAt = lastRecordAt
            $0.endedAt = date
            $0.endNote = cause.note
        }
        notBefore = date.addingTimeInterval(Self.minimumReconnectDelay.timeInterval)

        switch mode {
        case .manual:
            refresh("Manual connection ended. \(cause.note)")
            evaluate()
            return
        case .pairing:
            if pairing != nil, pairing != .paired, cause != .pairingCancelled, cause != .pairingStarted {
                if case .failed = pairing {} else {
                    pairing = .failed("\(BLEBikeService.withoutFinalPeriod(cause.detail)).")
                }
            }
            failure = nil
            refresh("Pairing connection ended. \(cause.note)")
            return
        case .automatic:
            break
        }

        switch cause {
        case .disconnectButton, .writeTrialStop:
            isPausedByOwner = true
        case .setupFailed(let reason), .connectFailed(let reason):
            if failure == nil {
                failure = Failure(reason: reason, step: Self.step(for: phase))
            }
        case .linkLost(let error):
            if phase == .connected {
                let code = error?.cbErrorCode ?? (error?.isConnectionTimeout == true ? BikeDisconnectCause.connectionTimeoutCode : nil)
                lastEnd = LinkEnd(date: date, note: cause.detail, isIgnitionOff: code == BikeDisconnectCause.connectionTimeoutCode)
            } else if phase != .waitingForBike {
                failure = Failure(reason: "The link ended before the bike was set up: \(cause.detail)", step: Self.step(for: phase))
            }
        case .bluetoothUnavailable:
            if phase == .connected {
                lastEnd = LinkEnd(date: date, note: cause.detail, isIgnitionOff: false)
            }
        case .sourceSwitched, .pairingStarted, .pairingCancelled, .automaticConnectingTurnedOff, .bikeForgotten:
            break
        }
        refresh(cause.note)
        if isEligible {
            service.log(.event, "Next pending connection request in \(Self.minimumReconnectDelay.formatted(.units(allowed: [.seconds]))) at the earliest")
        }
        evaluate()
    }

    private static func step(for phase: BLEBikeService.Phase) -> BikeConnectionStep {
        switch phase {
        case .idle, .waitingForBike, .connecting: .connect
        case .discovering: .discovery
        case .enablingNotifications: .notify
        case .connected: .openingSequence
        }
    }

    // MARK: The pending request

    private var isEligible: Bool {
        isStarted && pairing == nil && isPaired && connectsAutomatically && isRealSource
            && service.isActive && service.radioState == .poweredOn && !isPausedByOwner && failure == nil
    }

    private func evaluate() {
        guard isStarted, pairing == nil else { return }
        if restored != nil, service.isActive, service.radioState == .poweredOn {
            adoptRestored()
        }
        guard isEligible else {
            reissueTask?.cancel()
            reissueTask = nil
            return
        }
        guard service.phase == .idle, let id = service.rememberedPeripheral else { return }
        let now = clock.now()
        if let notBefore, now < notBefore {
            scheduleReissue(after: notBefore.timeIntervalSince(now))
            return
        }
        notBefore = nil
        if service.requestAutomaticConnection(to: id) {
            beginTiming(.automatic)
            refresh("Pending connection request issued")
        } else {
            failure = Failure(reason: "iOS does not know the paired bike any more. Pair it again.", step: .connect)
            refresh("Pending connection request refused")
        }
    }

    private func adoptRestored() {
        guard let peripherals = restored else { return }
        restored = nil
        let remembered = service.rememberedPeripheral
        for peripheral in peripherals where peripheral.state != .disconnected {
            guard peripheral.id == remembered, isEligible, service.phase == .idle else {
                let reason = peripheral.id == remembered ? "automatic connecting is not active" : "not the paired bike"
                service.releaseRestored(peripheral.id, because: reason)
                continue
            }
            switch peripheral.state {
            case .connected:
                let ran = defaults.bool(forKey: settings.sequenceRanOnLinkKey)
                beginTiming(.restored)
                link = .discovering
                service.adoptRestoredLink(peripheral.id, runsOpeningSequence: !ran)
                refresh("Restored by iOS with a connected link")
            case .connecting:
                service.adoptRestoredRequest(peripheral.id)
                refresh("Restored by iOS with a pending request")
            case .disconnecting, .disconnected:
                service.releaseRestored(peripheral.id, because: "the link was ending")
            }
        }
    }

    private func scheduleReissue(after seconds: TimeInterval) {
        guard reissueTask == nil else { return }
        let clock = clock
        reissueTask = Task { [weak self] in
            try? await clock.sleep(.milliseconds(Int((seconds * 1000).rounded(.up))))
            guard !Task.isCancelled, let self else { return }
            reissueTask = nil
            evaluate()
        }
    }

    // What the no-data timer counts from.
    enum NoDataStart {
        case notify
        case openingSequence
        case start

        var cause: String {
            switch self {
            case .notify: "No data after notify on a link whose opening sequence already ran"
            case .openingSequence: "No data after the opening sequence"
            case .start: "No data after START"
            }
        }
    }

    nonisolated static func notifyCause(runsOpeningSequence: Bool, isManual: Bool) -> String {
        if runsOpeningSequence {
            return "Notify on 5501 enabled; opening sequence due"
        }
        return isManual
            ? "Notify on 5501 enabled; the opening sequence was not run on this link"
            : "Notify on 5501 enabled; the opening sequence already ran on this link"
    }

    private func scheduleNoDataNotice(after start: NoDataStart) {
        noDataTask?.cancel()
        let clock = clock
        noDataTask = Task { [weak self] in
            try? await clock.sleep(Self.noDataTimeout)
            guard !Task.isCancelled, let self, link == .startingStream else { return }
            noDataTask = nil
            link = .noData
            service.log(.event, "Connected, but no record arrived within \(Self.noDataTimeout.formatted(.units(allowed: [.seconds]))). Nothing was resent.")
            refresh(start.cause)
        }
    }

    private func cancelTimers() {
        reissueTask?.cancel()
        reissueTask = nil
        noDataTask?.cancel()
        noDataTask = nil
    }

    // MARK: Pairing left to iOS

    private var isSettingUp: Bool {
        link == .discovering || link == .enablingNotify
    }

    private func schedulePairingPrompt() {
        pairingPromptTask?.cancel()
        let clock = clock
        pairingPromptTask = Task { [weak self] in
            try? await clock.sleep(Self.pairingPromptDelay)
            guard !Task.isCancelled, let self, link == .enablingNotify else { return }
            pairingPromptTask = nil
            showPairingPrompt(because: "notify on 5501 was not confirmed within \(Self.pairingPromptDelay.formatted(.units(allowed: [.seconds])))")
        }
    }

    // Shows the plain line only. iOS shows its own pop-up for the number on the bike's display.
    private func showPairingPrompt(because reason: String) {
        pairingPromptTask?.cancel()
        pairingPromptTask = nil
        guard !showsPairingPrompt else { return }
        showsPairingPrompt = true
        service.log(.event, "Waiting for iOS pairing: \(reason). Showing \"\(Self.pairingPromptText)\"")
        service.extendSetupLimit()
    }

    private func hidePairingPrompt() {
        pairingPromptTask?.cancel()
        pairingPromptTask = nil
        showsPairingPrompt = false
    }

    // MARK: State

    private func computeState() -> BikeConnectionManagerState {
        if let link {
            switch link {
            case .linking: return .linking
            case .discovering: return .discovering
            case .enablingNotify: return .enablingNotify
            case .startingStream: return .startingStream
            case .noData: return .connectedNoData
            case .live: return .live
            }
        }
        guard isRealSource else { return .demoData }
        guard isPaired else { return .unpaired }
        switch service.radioState {
        case .unsupported: return .bluetoothUnavailable
        case .unauthorized: return .bluetoothUnauthorized
        case .poweredOff: return .bluetoothOff
        case .unknown, .resetting, .poweredOn: break
        }
        guard connectsAutomatically else { return .automaticOff }
        if let failure {
            return .failed(reason: failure.reason, step: failure.step)
        }
        if isPausedByOwner {
            return .pausedByOwner
        }
        if let lastEnd {
            return .bikeOff(since: lastEnd.date, cause: lastEnd.note, isIgnitionOff: lastEnd.isIgnitionOff)
        }
        return .waitingForBike
    }

    private func refresh(_ cause: String, recordingUnchanged: Bool = false) {
        let next = computeState()
        guard next != state || recordingUnchanged else { return }
        state = next
        history.append(StateChange(date: clock.now(), state: next, cause: cause))
        if history.count > Self.historyLimit {
            history.removeFirst(history.count - Self.historyLimit)
        }
        service.log(.event, "Connection manager: \(next.summary) (\(BLEBikeService.withoutFinalPeriod(cause)))")
    }

    private func beginTiming(_ kind: ConnectionTiming.Kind) {
        timings.append(ConnectionTiming(id: nextTimingID, kind: kind, requestedAt: clock.now()))
        nextTimingID += 1
        if timings.count > Self.historyLimit {
            timings.removeFirst(timings.count - Self.historyLimit)
        }
    }

    private func updateTiming(_ change: (inout ConnectionTiming) -> Void) {
        guard let index = timings.indices.last, timings[index].endedAt == nil else { return }
        change(&timings[index])
    }
}
