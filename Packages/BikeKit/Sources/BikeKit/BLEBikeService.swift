import BikeProtocol
import Foundation
import Observation

// The real bike: scan, connect, discover, enable notifications on 5501, read a few read-only characteristics
// and feed 5501 through the N112 parser. The only write is write(_:), which sends an approved record to 5502
// without response. It never retries on its own. Automatic connections are asked for by BikeConnectionManager,
// which decides when a pending request is issued; this service only carries them out.
@MainActor
@Observable
public final class BLEBikeService: BikeTrafficLogging {
    public enum Phase: Hashable, Sendable {
        case idle
        case waitingForBike
        case connecting
        case discovering
        case enablingNotifications
        case connected
    }

    public enum ConnectionMode: Hashable, Sendable {
        case manual
        case automatic
        case pairing
    }

    // What BikeConnectionManager hears from this service.
    enum LinkEvent {
        case radioChanged(BikeRadioState)
        case restored([BikeRestoredPeripheral])
        case connectRequested(Date)
        case linked(Date)
        case discovered(Date)
        case notifyEnabled(Date, runsOpeningSequence: Bool)
        case startSent(Date)
        case openingSequenceStarted
        case openingSequenceFinished
        case openingSequenceFailed(String)
        case firstRecord(Date)
        case ended(BikeDisconnectCause, mode: ConnectionMode, phase: Phase, at: Date, lastRecordAt: Date?)
    }

    public enum ScanStopReason: Hashable, Sendable {
        case timeout
        case connect
        case owner
        case sourceSwitch
        case bluetoothOff

        var text: String {
            switch self {
            case .timeout: "timeout"
            case .connect: "connect"
            case .owner: "owner"
            case .sourceSwitch: "source switch"
            case .bluetoothOff: "Bluetooth off"
            }
        }
    }

    // The latest value of a record whose changes are logged, and when it last changed. Kept raw.
    public struct WatchedValue: Hashable, Sendable {
        public let payload: [UInt8]
        public let changedAt: Date

        public var hex: String { BikeIdentifierMask.hex(payload, masking: []) }
    }

    public struct InfoReading: Hashable, Sendable, Identifiable {
        public let name: String
        public let characteristic: BikeCharacteristicID
        public let result: Result<[UInt8], BikeTransportError>
        public let isIdentifying: Bool

        public var id: BikeCharacteristicID { characteristic }
    }

    public struct FieldReading: Hashable, Sendable, Identifiable {
        public let tag: N112Tag
        // The record as received, with unique ID bytes zeroed at maskedOffsets.
        public let bytes: [UInt8]
        public let value: String
        public let updatedAt: Date
        public var maskedOffsets: Set<Int> = []

        public var id: N112Tag { tag }
        public var isIdentifying: Bool { tag == .uniqueID }
        public var maskedHex: String { BikeIdentifierMask.hex(bytes, masking: maskedOffsets) }
    }

    public struct UnparsedRun: Hashable, Sendable, Identifiable {
        public let id: Int
        public let bytes: [UInt8]
        public let receivedAt: Date
    }

    nonisolated public static let n112Service = "00005500-D102-11E1-9B23-000240198212"
    nonisolated public static let notifyCharacteristic = BikeCharacteristicID(service: n112Service, characteristic: "00005501-D102-11E1-9B23-000240198212")
    nonisolated public static let readOnlyInfoCharacteristic = BikeCharacteristicID(service: n112Service, characteristic: "00005504-D102-11E1-9B23-000240198212")
    nonisolated public static let deviceInformationService = "180A"
    nonisolated public static let infoCharacteristics: [(name: String, id: BikeCharacteristicID, isIdentifying: Bool)] = [
        ("Model number", BikeCharacteristicID(service: deviceInformationService, characteristic: "2A24"), false),
        ("Serial number", BikeCharacteristicID(service: deviceInformationService, characteristic: "2A25"), true),
        ("Hardware revision", BikeCharacteristicID(service: deviceInformationService, characteristic: "2A27"), false),
        ("Firmware revision", BikeCharacteristicID(service: deviceInformationService, characteristic: "2A26"), false),
        ("Software revision", BikeCharacteristicID(service: deviceInformationService, characteristic: "2A28"), false),
        ("5504", readOnlyInfoCharacteristic, false),
    ]
    nonisolated public static let unparsedLimit = 50

    public private(set) var status = BikeStatus.disconnected
    public private(set) var radioState: BikeRadioState
    public private(set) var phase = Phase.idle
    public private(set) var connectionMode: ConnectionMode?
    public private(set) var isScanning = false
    public private(set) var advertisements: [BikeAdvertisement] = []
    public private(set) var connectedName: String?
    public private(set) var gattTable: [BikeGATTService] = []
    public private(set) var failure: String?
    public private(set) var lastDisconnectCause: BikeDisconnectCause?
    public private(set) var infoReadings: [InfoReading] = []
    public private(set) var isReadingInfo = false
    public private(set) var hasReadInfo = false
    public private(set) var fields: [N112Tag: FieldReading] = [:]
    public private(set) var unparsed: [UnparsedRun] = []
    public internal(set) var trialSessions: [BikeWriteTrialSession] = []
    public internal(set) var sendingStep: BikeWriteStep?
    public internal(set) var activeWindow: BikeListeningWindow?
    public private(set) var watchedValues: [N112Tag: WatchedValue] = [:]
    public internal(set) var markers: [OwnerMarkerEntry] = []
    // When the owner last asked for a rider name to be sent, kept for the 10 s wait between sends.
    public internal(set) var lastRiderNameSentAt: Date?
    // When the Developer screen's phone status test last tried to send, kept for the 1.5 s spacing.
    public internal(set) var lastPhoneStatusTestAt: Date?

    @ObservationIgnored let transport: any BikeTransport
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored let rememberedPeripheralKey: String
    @ObservationIgnored private let scanTimeout: Duration
    @ObservationIgnored private let connectTimeout: Duration
    @ObservationIgnored let setupTimeout: Duration
    @ObservationIgnored let pairingSetupTimeout: Duration
    @ObservationIgnored let listeningWindowDuration: Duration
    @ObservationIgnored let phoneStatusGap: Duration
    @ObservationIgnored let clock: BikeClock
    @ObservationIgnored let openingSequenceSettings: OpeningSequenceSettings
    @ObservationIgnored let phoneStatusSettings: ClusterPhoneStatusSettings
    @ObservationIgnored let phoneNetwork: (any PhoneNetworkReading)?
    @ObservationIgnored private let statusBroadcaster = StatusBroadcaster()
    @ObservationIgnored private let trafficBroadcaster = TrafficBroadcaster()
    @ObservationIgnored private var parser = N112StreamParser()
    @ObservationIgnored private var accumulator = N112TelemetryAccumulator()
    @ObservationIgnored var peripheral: UUID?
    @ObservationIgnored private var pendingInfoReads: [(name: String, id: BikeCharacteristicID, isIdentifying: Bool)] = []
    @ObservationIgnored private var scanTimer: Task<Void, Never>?
    @ObservationIgnored private var connectTimer: Task<Void, Never>?
    @ObservationIgnored private var setupTimer: Task<Void, Never>?
    @ObservationIgnored private var setupLinkedAt: Date?
    @ObservationIgnored private(set) var isSetupLimitExtended = false
    @ObservationIgnored private var lastRecordAt: Date?
    @ObservationIgnored var nextMarkerID = 1
    @ObservationIgnored var linkObserver: ((LinkEvent) -> Void)?
    @ObservationIgnored private var runsSequenceOnThisLink = true
    @ObservationIgnored private(set) var hasReceivedRecord = false
    @ObservationIgnored var isActive = false
    @ObservationIgnored private var nextUnparsedID = 0
    @ObservationIgnored private var nextSessionID = 1
    @ObservationIgnored var trialTask: Task<Void, Never>?
    @ObservationIgnored var sequenceTask: Task<Void, Never>?
    @ObservationIgnored var healthTask: Task<Void, Never>?

    public init(
        transport: any BikeTransport,
        defaults: UserDefaults = .standard,
        rememberedPeripheralKey: String,
        scanTimeout: Duration = .seconds(20),
        connectTimeout: Duration = .seconds(15),
        setupTimeout: Duration = BikeConnectionManager.notifyTimeout,
        pairingSetupTimeout: Duration = BikeConnectionManager.pairingNotifyTimeout,
        listeningWindow: Duration = .seconds(10),
        phoneStatusGap: Duration = .milliseconds(200),
        clock: BikeClock = .system,
        openingSequenceSettings: OpeningSequenceSettings = .standard,
        phoneStatusSettings: ClusterPhoneStatusSettings = .standard,
        phoneNetwork: (any PhoneNetworkReading)? = nil
    ) {
        self.transport = transport
        self.defaults = defaults
        self.rememberedPeripheralKey = rememberedPeripheralKey
        self.scanTimeout = scanTimeout
        self.connectTimeout = connectTimeout
        self.setupTimeout = setupTimeout
        self.pairingSetupTimeout = pairingSetupTimeout
        listeningWindowDuration = listeningWindow
        self.phoneStatusGap = phoneStatusGap
        self.clock = clock
        self.openingSequenceSettings = openingSequenceSettings
        self.phoneStatusSettings = phoneStatusSettings
        self.phoneNetwork = phoneNetwork
        radioState = transport.radioState
        transport.onEvent = { [weak self] event in
            self?.handle(event)
        }
    }

    public var rememberedPeripheral: UUID? {
        defaults.string(forKey: rememberedPeripheralKey).flatMap(UUID.init(uuidString:))
    }

    public var isBusy: Bool {
        phase != .idle && phase != .connected
    }

    public func statusUpdates() -> AsyncStream<BikeStatus> {
        statusBroadcaster.updates(startingWith: status)
    }

    public func trafficUpdates() -> AsyncStream<BikeTrafficEntry> {
        trafficBroadcaster.updates()
    }

    public func start() {
        guard !isActive else { return }
        isActive = true
        transport.activate()
        radioState = transport.radioState
    }

    public func stop() {
        stopEndingConnection()
    }

    // Returns the cause when stopping ended a connection, so the selector can log it after it stops forwarding.
    @discardableResult
    func stopEndingConnection() -> BikeDisconnectCause? {
        guard isActive else { return nil }
        isActive = false
        stopScan(.sourceSwitch)
        guard phase != .idle else { return nil }
        let cause = BikeDisconnectCause.sourceSwitched(to: .mock)
        end(cause)
        return cause
    }

    public func scan() {
        guard isActive, radioState == .poweredOn, !isScanning, phase == .idle else { return }
        failure = nil
        advertisements = []
        isScanning = true
        transport.startScan()
        log(.event, "Scan started (no service filter, keeping names starting with \(BikeIdentifierMask.namePrefix))")
        let timeout = scanTimeout
        scanTimer = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self, isScanning else { return }
            stopScan(.timeout, after: timeout)
        }
    }

    public func stopScan() {
        stopScan(.owner)
    }

    func stopScan(_ reason: ScanStopReason, after timeout: Duration? = nil) {
        scanTimer?.cancel()
        scanTimer = nil
        guard isScanning else { return }
        isScanning = false
        transport.stopScan()
        let after = timeout.map { " after \($0.formatted(.units(allowed: [.seconds])))" } ?? ""
        log(.event, "Scan stopped (\(reason.text))\(after): \(advertisements.count) bike(s) found")
    }

    public func connect(to advertisement: BikeAdvertisement) {
        guard isActive, phase == .idle else { return }
        stopScan(.connect)
        guard transport.connect(advertisement.id) else {
            fail("Could not connect: the bike is no longer known to iOS. Scan again.")
            return
        }
        beginConnecting(advertisement.id, name: advertisement.maskedName, mode: .manual)
    }

    // Pairing: connects to the bike the owner picked and runs the opening sequence, without storing it.
    // BikeConnectionManager stores it once the sequence has gone out.
    func connectForPairing(to advertisement: BikeAdvertisement) -> Bool {
        guard isActive, phase == .idle else { return false }
        stopScan(.connect)
        guard transport.connect(advertisement.id) else {
            failure = "Could not connect: the bike is no longer known to iOS. Scan again."
            log(.event, "Pairing: could not connect, iOS no longer knows that bike. Not retrying.")
            return false
        }
        beginConnecting(advertisement.id, name: advertisement.maskedName, mode: .pairing)
        return true
    }

    // The one pending connection request to the paired bike: iOS completes it, with no timeout, when the
    // bike appears. Refused unless nothing else is connecting or connected.
    func requestAutomaticConnection(to id: UUID) -> Bool {
        guard isActive, phase == .idle, radioState == .poweredOn else { return false }
        stopScan(.connect)
        guard transport.retrieve(id), transport.connect(id) else {
            log(.event, "Pending connection request refused: iOS does not know the paired bike. Not retrying.")
            return false
        }
        prepareConnection(id, name: nil, mode: .automatic)
        phase = .waitingForBike
        publish(.disconnected)
        log(.event, "Pending connection request issued to iOS for the paired bike, with no timeout")
        return true
    }

    // A link iOS kept while Kestrel was not running. It is treated as unverified: services are discovered
    // and notify is enabled again, and the opening sequence runs only if it has not run on this link.
    func adoptRestoredLink(_ id: UUID, runsOpeningSequence: Bool) {
        guard isActive, phase == .idle else { return }
        prepareConnection(id, name: nil, mode: .automatic)
        runsSequenceOnThisLink = runsOpeningSequence
        phase = .discovering
        publish(BikeStatus(connection: .connecting))
        log(.event, "Restored by iOS: a connected link, treated as unverified. Discovering services again\(runsOpeningSequence ? "" : "; the opening sequence already ran on this link and is not sent again")")
        startSetupTimer()
        transport.discoverGATT(id)
    }

    // A pending request iOS kept while Kestrel was not running. Kept as the one pending request.
    func adoptRestoredRequest(_ id: UUID) {
        guard isActive, phase == .idle else { return }
        prepareConnection(id, name: nil, mode: .automatic)
        phase = .waitingForBike
        publish(.disconnected)
        log(.event, "Restored by iOS: the pending connection request is still outstanding; no new request issued")
    }

    func releaseRestored(_ id: UUID, because reason: String) {
        transport.cancelConnection(id)
        log(.event, "Restored by iOS: link or request cancelled, \(reason)")
    }

    func remember(_ id: UUID) {
        defaults.set(id.uuidString, forKey: rememberedPeripheralKey)
    }

    func forgetRemembered() {
        defaults.removeObject(forKey: rememberedPeripheralKey)
    }

    // Pairing finished: the link it made carries on as the automatic connection.
    func adoptPairingConnection() {
        guard connectionMode == .pairing else { return }
        connectionMode = .automatic
    }

    public func reconnect() {
        guard isActive, phase == .idle, radioState == .poweredOn, let remembered = rememberedPeripheral else { return }
        stopScan(.connect)
        guard transport.retrieve(remembered), transport.connect(remembered) else {
            fail("Reconnect failed: iOS does not know the remembered bike any more. Scan again.")
            return
        }
        beginConnecting(remembered, name: nil, mode: .manual)
    }

    public func disconnect() {
        end(.disconnectButton)
    }

    // Screen and app lifecycle lines for the log. They never change the connection.
    public func logLifecycle(_ note: String) {
        guard isActive else { return }
        log(.event, "Lifecycle: \(note)")
    }

    // The only way to write to the bike, for the write trial and the opening sequence alike. Refuses, writes
    // nothing and stops the write trial unless the record goes to 5502 without response, the real source is
    // active, the bike is connected with notify on 5501 confirmed, and CoreBluetooth is ready. Nothing is
    // queued or retried.
    public func write(
        _ record: BikeWriteRecord,
        to characteristic: BikeCharacteristicID = BikeWritePolicy.characteristic,
        type: BikeWriteType = .withoutResponse,
        origin: BikeWriteOrigin = .writeTrial
    ) throws(BikeWriteError) {
        do throws(BikeWriteError) {
            try BikeWritePolicy.validate(characteristic, type: type)
            guard isActive else { throw .realSourceNotActive }
            switch phase {
            case .connected: break
            case .enablingNotifications: throw .notifyNotConfirmed
            case .idle, .waitingForBike, .connecting, .discovering: throw .notConnected
            }
            guard let peripheral else { throw .notConnected }
            guard openSession?.haltReason == nil else { throw .trialStopped }
            guard hasWritableCharacteristic else { throw .characteristicMissing }
            guard transport.canSendWriteWithoutResponse(peripheral) else { throw .notReady }
            try transport.write(record, to: characteristic, type: type, on: peripheral)
        } catch {
            refuse(record, to: characteristic, error, origin: origin)
            throw error
        }
        let now = clock.now()
        let write = BikeTrialWrite(step: record.step, bytes: record.loggedBytes, date: now, characteristic: characteristic.characteristic, accepted: true, outcome: Self.acceptedOutcome, origin: origin, maskedOffsets: record.maskedOffsets)
        updateOpenSession { $0.writes.append(write) }
        log(.sent, Self.sentNote(record, origin: origin), bytes: record.loggedBytes, maskedOffsets: record.maskedOffsets)
        if record == .start {
            beginStreamHealth(at: now)
            linkObserver?(.startSent(now))
        }
    }

    private static func prefix(_ origin: BikeWriteOrigin) -> String {
        switch origin {
        case .openingSequence: "Opening sequence: "
        case .phoneStatusTest: "Phone status test: "
        case .writeTrial, .riderNameSetting: ""
        }
    }

    // The owner's rider name appears only as its length: "M record sent (rider name, 5 characters)".
    // A Developer phone status test reads "Phone status sent: signal 4, battery 4, class 0".
    static func sentNote(_ record: BikeWriteRecord, origin: BikeWriteOrigin) -> String {
        if case .riderNameSetting(let name) = record {
            return "M record sent (rider name, \(name.count) characters) to 5502, without response: \(acceptedOutcome)"
        }
        if origin == .phoneStatusTest, case .phoneStatus(let status) = record {
            return "\(PhoneStatusTest.sentNote(status)). Developer test, one X to 5502, without response: \(acceptedOutcome)"
        }
        return "\(prefix(origin))Write \(record.step.code) to 5502, without response: \(acceptedOutcome)"
    }

    nonisolated public static let pairingNeededMessage = "The bike needs to be paired. Enter the number shown on the bike's display when iOS asks."

    nonisolated public static let acceptedOutcome = "accepted by CoreBluetooth (write without response has no acknowledgement)"

    private var hasWritableCharacteristic: Bool {
        gattTable
            .first { $0.uuid == BikeWritePolicy.characteristic.service }?
            .characteristics.first { $0.uuid == BikeWritePolicy.characteristic.characteristic }?
            .properties.contains(.writeWithoutResponse) ?? false
    }

    private func refuse(_ record: BikeWriteRecord, to characteristic: BikeCharacteristicID, _ error: BikeWriteError, origin: BikeWriteOrigin) {
        let write = BikeTrialWrite(step: record.step, bytes: record.loggedBytes, date: clock.now(), characteristic: characteristic.characteristic, accepted: false, outcome: error.message, origin: origin, maskedOffsets: record.maskedOffsets)
        log(.event, "\(Self.prefix(origin))Write \(record.loggedTitle) to \(characteristic.characteristic) not sent. \(error.message)", bytes: record.loggedBytes, maskedOffsets: record.maskedOffsets)
        guard openSession != nil else { return }
        let isFirstError = openSession?.haltReason == nil
        updateOpenSession {
            $0.writes.append(write)
            $0.haltReason = $0.haltReason ?? error.message
        }
        if isFirstError {
            failure = "Write trial stopped. \(error.message)"
        }
    }

    public func readInfo() {
        guard phase == .connected, !isReadingInfo, let peripheral else { return }
        let available = Set(gattTable.flatMap { service in
            service.characteristics.filter { $0.properties.contains(.read) }.map { BikeCharacteristicID(service: service.uuid, characteristic: $0.uuid) }
        })
        pendingInfoReads = Self.infoCharacteristics.filter { available.contains($0.id) }
        let missing = Self.infoCharacteristics.filter { !available.contains($0.id) }.map(\.name)
        if !missing.isEmpty {
            log(.event, "Read info: not present or not readable: \(missing.joined(separator: ", "))")
        }
        infoReadings = []
        hasReadInfo = true
        guard !pendingInfoReads.isEmpty else { return }
        isReadingInfo = true
        transport.read(peripheral, pendingInfoReads[0].id)
    }

    private func prepareConnection(_ id: UUID, name: String?, mode: ConnectionMode) {
        peripheral = id
        connectionMode = mode
        connectedName = name
        failure = nil
        gattTable = []
        infoReadings = []
        hasReadInfo = false
        fields = [:]
        unparsed = []
        parser.reset()
        accumulator = N112TelemetryAccumulator()
        runsSequenceOnThisLink = true
        hasReceivedRecord = false
        lastRecordAt = nil
        watchedValues = [:]
        setupLinkedAt = nil
        isSetupLimitExtended = false
    }

    private func beginConnecting(_ id: UUID, name: String?, mode: ConnectionMode) {
        prepareConnection(id, name: name, mode: mode)
        phase = .connecting
        publish(BikeStatus(connection: .connecting))
        log(.event, "Connecting to \(name ?? "the remembered bike")")
        if mode == .manual {
            linkObserver?(.connectRequested(clock.now()))
        }
        let timeout = connectTimeout
        connectTimer = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self, isBusy else { return }
            abort("Connection timed out after \(timeout.formatted(.units(allowed: [.seconds])))")
        }
    }

    // Automatic and pairing connections: from the link coming up to notify on 5501 confirmed. On a new bond
    // iOS shows its passkey pop-up while notify is being enabled, which took 9.5 s from link up on the bike,
    // so pairing connections, and any setup the app went inactive in, get the longer limit.
    private func startSetupTimer() {
        setupLinkedAt = clock.now()
        isSetupLimitExtended = connectionMode == .pairing
        scheduleSetupTimer()
    }

    private func scheduleSetupTimer() {
        setupTimer?.cancel()
        guard let linkedAt = setupLinkedAt else { return }
        let limit = isSetupLimitExtended ? pairingSetupTimeout : setupTimeout
        let isExtended = isSetupLimitExtended
        let remaining = linkedAt.addingTimeInterval(limit.timeInterval).timeIntervalSince(clock.now())
        let clock = clock
        setupTimer = Task { [weak self] in
            try? await clock.sleep(.milliseconds(max(Int((remaining * 1000).rounded(.up)), 0)))
            guard !Task.isCancelled, let self, phase == .discovering || phase == .enablingNotifications else { return }
            let within = limit.formatted(.units(allowed: [.seconds]))
            abort(isExtended ? "The pairing process was not completed within \(within)" : "Notify on 5501 was not confirmed within \(within)")
        }
    }

    // Allows the longer limit, counted from link up, for the setup under way. Nothing is retried or resent.
    func extendSetupLimit() {
        guard setupTimer != nil, !isSetupLimitExtended, phase == .discovering || phase == .enablingNotifications else { return }
        isSetupLimitExtended = true
        log(.event, "Setup limit extended to \(pairingSetupTimeout.formatted(.units(allowed: [.seconds]))) from link up while iOS pairing may be under way")
        scheduleSetupTimer()
    }

    private func handle(_ event: BikeTransportEvent) {
        switch event {
        case .radioStateChanged(let state):
            radioState = state
            log(.event, "Bluetooth: \(Self.describe(state))")
            if state != .poweredOn {
                stopScan(.bluetoothOff)
                if phase != .idle {
                    if connectionMode == .manual {
                        failure = "Bluetooth turned \(Self.describe(state).lowercased())."
                    }
                    end(.bluetoothUnavailable(state))
                }
            }
            linkObserver?(.radioChanged(state))

        case .restored(let peripherals):
            let summary = peripherals.isEmpty ? "nothing" : "\(peripherals.count) peripheral(s)"
            log(.event, "Kestrel was relaunched by iOS for Bluetooth; iOS restored \(summary)")
            linkObserver?(.restored(peripherals))

        case .discovered(let advertisement):
            guard isScanning else { return }
            advertisements.removeAll { $0.id == advertisement.id }
            advertisements.append(advertisement)
            advertisements.sort { $0.rssi > $1.rssi }

        case .connected(let id):
            guard id == peripheral, phase == .connecting || phase == .waitingForBike else { return }
            if phase == .waitingForBike {
                publish(BikeStatus(connection: .connecting))
            }
            phase = .discovering
            log(.event, "Connected at the link level; discovering services and characteristics")
            if connectionMode != .manual {
                connectTimer?.cancel()
                connectTimer = nil
                startSetupTimer()
            }
            linkObserver?(.linked(clock.now()))
            transport.discoverGATT(id)

        case .failedToConnect(let id, let error):
            guard id == peripheral else { return }
            fail("Could not connect: \(error?.message ?? "no reason given")")

        case .disconnected(let id, let error):
            guard id == peripheral, phase != .idle else { return }
            let cause = BikeDisconnectCause.linkLost(error)
            if connectionMode == .manual {
                failure = "The bike disconnected unexpectedly: \(cause.detail). Kestrel did not reconnect."
            }
            end(cause)

        case .discoveredGATT(let id, let result):
            guard id == peripheral, phase == .discovering else { return }
            switch result {
            case .failure(let error):
                abort("Discovery failed: \(error.message)")
            case .success(let services):
                gattTable = services
                logGATT(services)
                linkObserver?(.discovered(clock.now()))
                enableNotifications(on: id)
            }

        case .notifyStateChanged(let id, let characteristic, let result):
            guard id == peripheral, characteristic == Self.notifyCharacteristic else { return }
            switch result {
            case .failure(let error) where error.requiresPairing:
                log(.event, "Enabling notifications on 5501 failed: \(error.message)")
                abort(Self.pairingNeededMessage)
            case .failure(let error):
                abort("Enabling notifications on 5501 failed: \(error.message)")
            case .success(false):
                abort("The bike turned notifications on 5501 off")
            case .success(true):
                guard phase == .enablingNotifications else { return }
                markConnected(id)
            }

        case .valueUpdated(let id, let characteristic, let result):
            guard id == peripheral else { return }
            if characteristic == Self.notifyCharacteristic, phase == .connected {
                switch result {
                case .success(let bytes): receive(bytes)
                case .failure(let error): log(.event, "5501 notification error: \(error.message)")
                }
            } else if isReadingInfo, let current = pendingInfoReads.first, current.id == characteristic {
                finishInfoRead(current, result: result)
            }
        }
    }

    private func enableNotifications(on id: UUID) {
        let hasNotify = gattTable
            .first { $0.uuid == Self.notifyCharacteristic.service }?
            .characteristics.first { $0.uuid == Self.notifyCharacteristic.characteristic }?
            .properties.contains(.notify) ?? false
        guard hasNotify else {
            abort("Service 5500 with notify characteristic 5501 was not found")
            return
        }
        phase = .enablingNotifications
        log(.event, "Enabling notifications on 5501")
        transport.enableNotifications(id, for: Self.notifyCharacteristic)
    }

    private func markConnected(_ id: UUID) {
        connectTimer?.cancel()
        connectTimer = nil
        setupTimer?.cancel()
        setupTimer = nil
        phase = .connected
        if connectionMode == .manual {
            remember(id)
        }
        var session = BikeWriteTrialSession(id: nextSessionID, startedAt: clock.now())
        session.runsOpeningSequenceAfterConnecting = switch connectionMode {
        case .automatic, .pairing: runsSequenceOnThisLink
        case .manual, nil: openingSequenceSettings.runsAfterConnecting(in: defaults)
        }
        trialSessions.append(session)
        nextSessionID += 1
        log(.event, "Notifications on 5501 enabled; connected and listening")
        publishTelemetry()
        linkObserver?(.notifyEnabled(session.startedAt, runsOpeningSequence: session.runsOpeningSequenceAfterConnecting))
        if session.runsOpeningSequenceAfterConnecting {
            startOpeningSequence(.automatic, plan: nil)
        }
    }

    private func receive(_ chunk: [UInt8]) {
        let maskedOffsets = Set(parser.uniqueIDOffsets(in: chunk))
        let masked = BikeIdentifierMask.masked(chunk, at: maskedOffsets)
        let events = parser.consume(chunk)
        let now = clock.now()
        let window = activeWindow
        let windowNote = window.map { ", window \($0.id) after \($0.step.code)" } ?? ""
        let maskNote = maskedOffsets.isEmpty ? "" : ", unique ID bytes masked"
        log(.received, "5501 notification, \(chunk.count) bytes\(windowNote)\(maskNote)", bytes: masked, maskedOffsets: maskedOffsets)
        updateOpenSession { $0.record(BikeTrialChunk(bytes: masked, receivedAt: now, window: window?.id, isIdentifying: false, maskedOffsets: maskedOffsets)) }
        for event in events {
            accumulator.apply(event, at: now)
            switch event {
            case .unparsed(let bytes):
                unparsed.append(UnparsedRun(id: nextUnparsedID, bytes: bytes, receivedAt: now))
                nextUnparsedID += 1
                if unparsed.count > Self.unparsedLimit {
                    unparsed.removeFirst(unparsed.count - Self.unparsedLimit)
                }
                log(.event, "Unparsed bytes, \(bytes.count)", bytes: bytes)
            case .record(let record):
                let recordMask: Set<Int> = record.tag == .uniqueID ? Set(1...N112Tag.uniqueIDPayloadLength) : []
                let bytes = BikeIdentifierMask.masked(record.bytes, at: recordMask)
                let reading = FieldReading(tag: record.tag, bytes: bytes, value: record.summary, updatedAt: now, maskedOffsets: recordMask)
                fields[record.tag] = reading
                updateOpenSession { $0.decoded[record.tag] = reading }
                watch(record, at: now)
                switch record {
                case .raw(.heartbeat, _):
                    // Not logged per record: the heartbeat comes about 10 times a second and its changes are
                    // logged by watch(_:at:). The raw bytes stay in the session's chunks.
                    break
                case .raw(let tag, _):
                    log(.event, "Raw record \(N112Record.tagHex(tag))", bytes: bytes, maskedOffsets: recordMask)
                case .fuel(let raw) where N112TelemetryAccumulator.fuelBars(raw) == nil:
                    log(.event, N112TelemetryAccumulator.fuelAnomalyNote, bytes: bytes)
                default:
                    break
                }
            }
        }
        let recordCount = events.filter { if case .record = $0 { true } else { false } }.count
        if recordCount > 0 {
            lastRecordAt = now
            updateOpenSession { $0.lastRecordAt = now }
        }
        recordStreamRecords(recordCount, at: now)
        publishTelemetry()
        if recordCount > 0, !hasReceivedRecord {
            hasReceivedRecord = true
            linkObserver?(.firstRecord(now))
        }
    }

    // One line per change of value, not per record. Only the heartbeat is interpreted, as the riding mode;
    // a first heartbeat with an unknown mode is logged once as well.
    private func watch(_ record: N112Record, at date: Date) {
        guard let label = Self.watchedLabels[record.tag] else { return }
        let payload = Array(record.bytes.dropFirst())
        let previous = watchedValues[record.tag]
        guard previous?.payload != payload else { return }
        watchedValues[record.tag] = WatchedValue(payload: payload, changedAt: date)
        let hex = BikeIdentifierMask.hex(payload, masking: [])
        if let previous {
            let meaning = record.ridingMode.map { mode in
                " (riding mode \(Self.modeText(previous.payload.first.map(RidingMode.init(raw:)))) to \(Self.modeText(mode)))"
            } ?? ""
            log(.event, "\(label) \(previous.hex) to \(hex)\(meaning)")
        } else if let mode = record.ridingMode, !mode.isKnown {
            log(.event, "\(label) \(hex): riding mode unknown, shown as no mode")
        }
    }

    nonisolated static func modeText(_ mode: RidingMode?) -> String {
        mode?.title ?? "unknown"
    }

    nonisolated public static let watchedLabels: [N112Tag: String] = [
        .heartbeat: "Heartbeat",
        .clusterEvent: "Cluster event",
        .gear: "Gear",
    ]

    private func finishInfoRead(_ current: (name: String, id: BikeCharacteristicID, isIdentifying: Bool), result: Result<[UInt8], BikeTransportError>) {
        pendingInfoReads.removeFirst()
        infoReadings.append(InfoReading(name: current.name, characteristic: current.id, result: result, isIdentifying: current.isIdentifying))
        switch result {
        case .success(let bytes):
            let ascii = Self.printableASCII(bytes).map { ", ASCII \"\(current.isIdentifying ? BikeIdentifierMask.maskedText($0) : $0)\"" } ?? ""
            log(.received, "Read \(current.name): \(bytes.count) bytes\(ascii)", bytes: bytes, isIdentifying: current.isIdentifying)
        case .failure(let error):
            pendingInfoReads = []
            isReadingInfo = false
            failure = "Reading \(current.name) failed (\(error.message)). Kestrel stopped reading."
            log(.event, "Read \(current.name) failed: \(error.message). Remaining reads skipped.")
            return
        }
        guard let next = pendingInfoReads.first, let peripheral else {
            isReadingInfo = false
            log(.event, "Read info finished")
            return
        }
        transport.read(peripheral, next.id)
    }

    private func abort(_ message: String) {
        failure = message
        end(.setupFailed(message))
    }

    private func fail(_ message: String) {
        failure = message
        guard phase != .idle else {
            log(.event, "\(Self.withoutFinalPeriod(message)). Not retrying.")
            return
        }
        end(.connectFailed(message))
    }

    // The single way a connection ends: cancels the link when Kestrel ends it, logs who ended it and why,
    // and resets. Nothing here reconnects.
    func end(_ cause: BikeDisconnectCause) {
        guard phase != .idle else { return }
        if cause.cancelsLink, let peripheral {
            transport.cancelConnection(peripheral)
        }
        let mode = connectionMode ?? .manual
        let endedPhase = phase
        let lastRecord = lastRecordAt
        log(.event, Self.logNote(for: cause, mode: mode, phase: endedPhase))
        resetConnection(cause)
        linkObserver?(.ended(cause, mode: mode, phase: endedPhase, at: clock.now(), lastRecordAt: lastRecord))
    }

    private static func logNote(for cause: BikeDisconnectCause, mode: ConnectionMode, phase: Phase) -> String {
        if phase == .waitingForBike, cause.cancelsLink {
            return "Pending connection request cancelled. \(cause.note)"
        }
        switch cause {
        case .linkLost where mode == .manual: return "\(cause.note). Not reconnecting."
        case .setupFailed, .connectFailed: return "\(cause.note). Not retrying."
        default: return cause.note
        }
    }

    private func resetConnection(_ cause: BikeDisconnectCause) {
        lastDisconnectCause = cause
        stopOpeningSequence(cause.note)
        healthTask?.cancel()
        healthTask = nil
        trialTask?.cancel()
        trialTask = nil
        sendingStep = nil
        closeListeningWindow(early: true)
        updateOpenSession {
            $0.disconnectReason = cause.note
            $0.endedAt = clock.now()
        }
        connectTimer?.cancel()
        connectTimer = nil
        setupTimer?.cancel()
        setupTimer = nil
        setupLinkedAt = nil
        peripheral = nil
        connectionMode = nil
        phase = .idle
        pendingInfoReads = []
        isReadingInfo = false
        parser.reset()
        accumulator = N112TelemetryAccumulator()
        publish(.disconnected)
    }

    private func publishTelemetry() {
        publish(BikeStatus(connection: .connected, telemetry: accumulator.telemetry))
    }

    private func publish(_ newStatus: BikeStatus) {
        guard newStatus != status else { return }
        status = newStatus
        statusBroadcaster.send(newStatus)
    }

    private func logGATT(_ services: [BikeGATTService]) {
        let count = services.reduce(0) { $0 + $1.characteristics.count }
        log(.event, "Discovered \(services.count) services, \(count) characteristics")
        for service in services {
            let characteristics = service.characteristics.map { "\($0.uuid) [\($0.properties.summary)]" }
            log(.event, "Service \(service.uuid): \(characteristics.isEmpty ? "no characteristics" : characteristics.joined(separator: "; "))")
        }
    }

    func log(_ direction: BikeTrafficEntry.Direction, _ note: String, bytes: [UInt8]? = nil, isIdentifying: Bool = false, maskedOffsets: Set<Int> = [], date: Date = .now, marker: OwnerMarker? = nil) {
        trafficBroadcaster.send(BikeTrafficEntry(date: date, direction: direction, bytes: bytes, note: note, origin: .realBike, isIdentifying: isIdentifying, maskedOffsets: maskedOffsets, marker: marker))
    }

    nonisolated public static func withoutFinalPeriod(_ text: String) -> String {
        var trimmed = Substring(text)
        while let last = trimmed.last, last == "." || last.isWhitespace {
            trimmed = trimmed.dropLast()
        }
        return String(trimmed)
    }

    public static func printableASCII(_ bytes: [UInt8]) -> String? {
        let trimmed = bytes.reversed().drop { $0 == 0 }.reversed()
        guard !trimmed.isEmpty, trimmed.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        return String(decoding: trimmed, as: UTF8.self)
    }

    nonisolated public static func describe(_ state: BikeRadioState) -> String {
        switch state {
        case .unknown: "Starting"
        case .resetting: "Resetting"
        case .unsupported: "Unavailable"
        case .unauthorized: "Not allowed"
        case .poweredOff: "Off"
        case .poweredOn: "On"
        }
    }
}

extension N112Record {
    public var tag: N112Tag {
        switch self {
        case .speed: .speed
        case .rpm: .rpm
        case .gear: .gear
        case .odometer: .odometer
        case .fuel: .fuel
        case .distanceToEmpty: .distanceToEmpty
        case .topSpeed: .topSpeed
        case .averageSpeed: .averageSpeed
        case .warning: .warning
        case .handlebarButton: .handlebarButton
        case .raw(let tag, _): tag
        }
    }

    // The record's bytes as received, rebuilt from the decoded value for known tags.
    public var bytes: [UInt8] {
        switch self {
        case .speed(let speed): [tag.rawValue, speed.raw, speed.unit.flag]
        case .averageSpeed(let speed): [tag.rawValue, speed.raw, speed.unit.flag]
        case .rpm(let value), .distanceToEmpty(let value): [tag.rawValue, UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
        case .gear(let value): [tag.rawValue, UInt8(value & 0xFF)]
        case .odometer(let odometer): [tag.rawValue, UInt8((odometer.raw >> 16) & 0xFF), UInt8((odometer.raw >> 8) & 0xFF), UInt8(odometer.raw & 0xFF), odometer.unit.flag]
        case .fuel(let bars): [tag.rawValue, bars ?? Self.fuelNoReading]
        case .topSpeed(let kmh, let ignored): [tag.rawValue, UInt8(kmh & 0xFF), ignored]
        case .warning(let code), .handlebarButton(let code): [tag.rawValue, code]
        case .raw(_, let bytes): bytes
        }
    }

    public var summary: String {
        switch self {
        case .speed(let speed): speed.kilometresPerHour.map { "Speed \(Int($0.rounded())) km/h" } ?? "Speed: no reading"
        case .rpm(let value): "RPM \(value)"
        case .gear(let value): value == Self.neutralGear ? "Gear N" : "Gear \(value)"
        case .odometer(let odometer):
            odometer.kilometres().map { "Odometer \($0.formatted(.number.precision(.fractionLength(1)))) km" }
                ?? "Odometer raw \(odometer.raw), unit flag \(odometer.unit.flag): not converted (unconfirmed unit)"
        case .fuel(let bars):
            N112TelemetryAccumulator.fuelBars(bars).map { "Fuel \($0) of \(BikeTelemetry.fuelBarCount) bars" } ?? "Fuel: unknown (outside 1 to \(BikeTelemetry.fuelBarCount) bars)"
        case .distanceToEmpty(let km): "Distance to empty \(km) km"
        case .topSpeed(let kmh, _): "Top speed \(kmh) km/h"
        case .averageSpeed(let speed): speed.kilometresPerHour.map { "Average speed this ride \(Int($0.rounded())) km/h" } ?? "Average speed: no reading"
        case .warning: "Warning byte (unconfirmed)"
        case .handlebarButton: "Handlebar button (unconfirmed)"
        case .raw(.heartbeat, _):
            ridingMode.map { mode in mode.title.map { "Riding mode \($0)" } ?? "Riding mode unknown (raw \(String(format: "%02X", mode.raw)))" } ?? Self.rawLabel(.heartbeat)
        case .raw(let tag, _): Self.rawLabel(tag)
        }
    }

    static func rawLabel(_ tag: N112Tag) -> String {
        switch tag {
        case .uniqueID: "Unique ID, hidden"
        case .heartbeat: "Heartbeat (unconfirmed)"
        case .bestZeroToSixty: "Best 0-60 (unconfirmed)"
        case .serviceReminder: "Service reminder (unconfirmed)"
        case .serviceDue: "Service due (unconfirmed)"
        case .tlTr: "TL/TR (unconfirmed)"
        case .clusterEvent: "Cluster event (unconfirmed)"
        case .locationTag: "Location tag (unconfirmed)"
        case .lean: "Lean (unconfirmed)"
        case .textJ: "Text J (unconfirmed)"
        case .textK: "Text K (unconfirmed)"
        default: "\(tag) (unconfirmed)"
        }
    }

    public static func tagHex(_ tag: N112Tag) -> String {
        String(format: "%02X", tag.rawValue)
    }
}
