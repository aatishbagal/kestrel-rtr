import BikeProtocol
import Foundation

public enum BikeTrialAnswer: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case unknown
    case yes
    case no

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unknown: "Unknown"
        case .yes: "Yes"
        case .no: "No"
        }
    }
}

// What the owner saw on the cluster after a step, ticked by hand.
public struct BikeTrialObservation: Hashable, Sendable, Codable {
    public var bluetoothIcon = BikeTrialAnswer.unknown
    public var telemetryStarted = BikeTrialAnswer.unknown
    public var connectionMessage = BikeTrialAnswer.unknown
    public var greeting = BikeTrialAnswer.unknown
    public var batteryIndicator = BikeTrialAnswer.unknown
    // Prompt 3.8, optional so that notes without it still decode. Nil means unknown.
    public var bluetoothIconSeenAfter: BluetoothIconMoment?

    public init(
        bluetoothIcon: BikeTrialAnswer = .unknown,
        telemetryStarted: BikeTrialAnswer = .unknown,
        connectionMessage: BikeTrialAnswer = .unknown,
        greeting: BikeTrialAnswer = .unknown,
        batteryIndicator: BikeTrialAnswer = .unknown,
        bluetoothIconSeenAfter: BluetoothIconMoment? = nil
    ) {
        self.bluetoothIcon = bluetoothIcon
        self.telemetryStarted = telemetryStarted
        self.connectionMessage = connectionMessage
        self.greeting = greeting
        self.batteryIndicator = batteryIndicator
        self.bluetoothIconSeenAfter = bluetoothIconSeenAfter
    }
}

public struct BikeTrialWrite: Hashable, Sendable {
    public let step: BikeWriteStep
    // The bytes as logged: the owner's rider name is zeroed at maskedOffsets and never stored.
    public let bytes: [UInt8]
    public let date: Date
    public let characteristic: String
    public let accepted: Bool
    public let outcome: String
    public let origin: BikeWriteOrigin
    public var maskedOffsets: Set<Int> = []

    public var maskedHex: String { BikeIdentifierMask.hex(bytes, masking: maskedOffsets) }
}

// What the cluster showed after the owner sent a rider name from Settings: whether the greeting appeared at
// the next ignition, and whether its text matched the typed name. The name itself is never stored here.
public enum RiderNameGreeting: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case unknown
    case shown
    case notShown
    case different

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unknown: "Unknown"
        case .shown: "Shown"
        case .notShown: "Not shown"
        case .different: "Different"
        }
    }
}

public struct RiderNameObservation: Hashable, Sendable, Codable {
    public var greetingAfterM = RiderNameGreeting.unknown
    public var greetingMatchesName = BikeTrialAnswer.unknown

    public init(greetingAfterM: RiderNameGreeting = .unknown, greetingMatchesName: BikeTrialAnswer = .unknown) {
        self.greetingAfterM = greetingAfterM
        self.greetingMatchesName = greetingMatchesName
    }
}

public struct BikeListeningWindow: Hashable, Sendable, Identifiable {
    public let id: Int
    public let step: BikeWriteStep
    public let startedAt: Date
    public let endsAt: Date
    public internal(set) var closedAt: Date?
    public internal(set) var endedEarly = false
}

public struct BikeTrialChunk: Hashable, Sendable {
    public let bytes: [UInt8]
    public let receivedAt: Date
    // The listening window the chunk arrived in, or nil outside every window.
    public let window: Int?
    public let isIdentifying: Bool
    // Offsets of unique ID bytes, zeroed in bytes before the chunk was stored.
    public var maskedOffsets: Set<Int> = []

    public var maskedHex: String { BikeIdentifierMask.hex(bytes, masking: maskedOffsets) }
}

// One connection from notify confirmed to disconnect. Step order and network class use reset with each.
public struct BikeWriteTrialSession: Hashable, Sendable, Identifiable {
    public static let chunkLimit = 10_000

    public let id: Int
    public let startedAt: Date
    public internal(set) var endedAt: Date?
    // The class byte of every X step sent in this connection, by the opening sequence or the write trial.
    public internal(set) var networkClassesSent: [PhoneNetworkClass] = []
    public internal(set) var writes: [BikeTrialWrite] = []
    public internal(set) var windows: [BikeListeningWindow] = []
    public internal(set) var received: [BikeTrialChunk] = []
    public internal(set) var droppedChunks = 0
    public internal(set) var decoded: [N112Tag: BLEBikeService.FieldReading] = [:]
    public internal(set) var observations: [BikeWriteStep: BikeTrialObservation] = [:]
    public internal(set) var haltReason: String?
    public internal(set) var disconnectReason: String?
    // Whether the opening sequence was due when notify was confirmed: the Developer toggle for a manual
    // connection; always for an automatic or pairing one, unless it already ran on a restored link.
    public internal(set) var runsOpeningSequenceAfterConnecting = false
    public internal(set) var openingSequence: OpeningSequenceRun?
    public internal(set) var streamHealth: BikeStreamHealth?
    public internal(set) var lastRecordAt: Date?
    // Present once a rider name was sent from Settings in this connection, for the owner's notes.
    public internal(set) var riderNameObservation: RiderNameObservation?
    // Every X sent from the Developer screen's phone status test in this connection, with the owner's notes.
    public internal(set) var phoneStatusTests: [PhoneStatusTestSend] = []

    public var stepsSent: Set<BikeWriteStep> {
        Set(writes.filter(\.accepted).map(\.step))
    }

    public var manualStepsSent: Set<BikeWriteStep> {
        Set(writes.filter { $0.accepted && $0.origin == .writeTrial }.map(\.step))
    }

    public var isOpen: Bool {
        endedAt == nil
    }

    // How long the bike had been silent when the link ended. Nil while connected or when no record came.
    public var secondsFromLastRecordToDisconnect: TimeInterval? {
        guard let endedAt, let lastRecordAt else { return nil }
        return max(endedAt.timeIntervalSince(lastRecordAt), 0)
    }

    // From notify on 5501 confirmed to the disconnect, or to now while still connected.
    public func connectedSeconds(at now: Date = .now) -> TimeInterval {
        max((endedAt ?? now).timeIntervalSince(startedAt), 0)
    }

    mutating func record(_ chunk: BikeTrialChunk) {
        received.append(chunk)
        if received.count > Self.chunkLimit {
            droppedChunks += received.count - Self.chunkLimit
            received.removeFirst(received.count - Self.chunkLimit)
        }
    }
}

extension BLEBikeService {
    public var openSession: BikeWriteTrialSession? {
        trialSessions.last.flatMap { $0.isOpen ? $0 : nil }
    }

    public var isWriteTrialAvailable: Bool {
        isActive && phase == .connected && openSession != nil
    }

    // A step may be sent once per session, after the step before it, with nothing else in flight. X may be
    // sent again only with a network class not yet tried in this session.
    public func canSend(_ step: BikeWriteStep, networkClass: BikeTrialNetworkClass? = nil) -> Bool {
        guard isWriteTrialAvailable, sendingStep == nil, activeWindow == nil, !isOpeningSequenceActive,
              let session = openSession, session.haltReason == nil else { return false }
        if let previous = step.previous, !session.stepsSent.contains(previous) {
            return false
        }
        if step == .phoneStatus {
            guard let networkClass else { return false }
            return !session.networkClassesSent.contains(networkClass.networkClass)
        }
        return !session.stepsSent.contains(step)
    }

    public func plan(_ step: BikeWriteStep, networkClass: BikeTrialNetworkClass, at date: Date = .now, calendar: Calendar = .current) -> BikeWritePlan? {
        guard canSend(step, networkClass: networkClass) else { return nil }
        return BikeWritePlan(step: step, networkClass: networkClass, at: date, calendar: calendar)
    }

    public func send(_ plan: BikeWritePlan) {
        guard canSend(plan.step, networkClass: plan.networkClass), let session = openSession else {
            log(.event, "\(plan.step.title) not sent: the step is not available now")
            return
        }
        sendingStep = plan.step
        if let networkClass = plan.networkClass {
            updateOpenSession { $0.networkClassesSent.append(networkClass.networkClass) }
            log(.event, "\(plan.step.title) with network class \(networkClass.rawValue)")
        }
        trialTask = Task { [weak self] in
            await self?.run(plan, session: session.id)
        }
    }

    // Cancels the listening window and disconnects. The owner reconnects by hand.
    public func stopWriteTrial() {
        trialTask?.cancel()
        trialTask = nil
        log(.event, "Write trial stopped by the owner")
        end(.writeTrialStop)
    }

    public func setObservation(_ observation: BikeTrialObservation, for step: BikeWriteStep, inSession id: Int) {
        guard let index = trialSessions.firstIndex(where: { $0.id == id }) else { return }
        trialSessions[index].observations[step] = observation
    }

    public func setRiderNameObservation(_ observation: RiderNameObservation, inSession id: Int) {
        guard let index = trialSessions.firstIndex(where: { $0.id == id }), trialSessions[index].riderNameObservation != nil else { return }
        trialSessions[index].riderNameObservation = observation
    }

    private func run(_ plan: BikeWritePlan, session id: Int) async {
        for (index, record) in plan.records.enumerated() {
            if index > 0 {
                try? await Task.sleep(for: phoneStatusGap)
                guard !Task.isCancelled, openSession?.id == id else { return }
            }
            do {
                try write(record)
            } catch {
                sendingStep = nil
                return
            }
        }
        sendingStep = nil
        let now = Date.now
        let window = BikeListeningWindow(
            id: (openSession?.windows.count ?? 0) + 1,
            step: plan.step,
            startedAt: now,
            endsAt: now.addingTimeInterval(listeningWindowDuration.timeInterval)
        )
        activeWindow = window
        updateOpenSession { $0.windows.append(window) }
        log(.event, "Listening window \(window.id) after \(plan.step.code) opened for \(listeningWindowDuration.formatted(.units(allowed: [.seconds])))")
        try? await Task.sleep(for: listeningWindowDuration)
        guard !Task.isCancelled, openSession?.id == id else { return }
        closeListeningWindow(early: false)
        trialTask = nil
    }

    func closeListeningWindow(early: Bool) {
        guard let window = activeWindow else { return }
        activeWindow = nil
        updateOpenSession { session in
            guard let index = session.windows.firstIndex(where: { $0.id == window.id }) else { return }
            session.windows[index].closedAt = .now
            session.windows[index].endedEarly = early
        }
        log(.event, early ? "Listening window \(window.id) cut short" : "Listening window \(window.id) closed")
    }

    func updateOpenSession(_ change: (inout BikeWriteTrialSession) -> Void) {
        guard let index = trialSessions.indices.last, trialSessions[index].isOpen else { return }
        change(&trialSessions[index])
    }
}

extension Duration {
    var timeInterval: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
