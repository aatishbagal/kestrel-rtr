import Foundation

// The time and the waits the opening sequence and the stream health readout use. Tests inject a fake one.
public struct BikeClock: Sendable {
    public let now: @MainActor @Sendable () -> Date
    public let sleep: @MainActor @Sendable (Duration) async throws -> Void

    public init(now: @escaping @MainActor @Sendable () -> Date, sleep: @escaping @MainActor @Sendable (Duration) async throws -> Void) {
        self.now = now
        self.sleep = sleep
    }

    public static let system = BikeClock(now: { .now }, sleep: { try await Task.sleep(for: $0) })
}

// The already approved records, sent automatically once per connection: V, X three times, START, then H for
// the current time. X carries the values resolved from Settings, Cluster phone status, when the plan is built
// (58 00 04 00 00 00 with the settings off). M is never part of it: the cluster stores the M text and greets
// the rider with it from then on.
public enum OpeningSequence {
    public static let steps: [BikeWriteStep] = [.deviceName, .phoneStatus, .start, .time]
    public static let delayAfterNotify = Duration.milliseconds(500)
    // Proven on the bike with 200 ms between the X repeats; shorter gaps are untested.
    public static let defaultGapMilliseconds = 500
    public static let gapRange = 100...1000
    public static let gapStep = 50

    public static func clampedGap(milliseconds: Int) -> Int {
        min(max(milliseconds, gapRange.lowerBound), gapRange.upperBound)
    }
}

public struct OpeningSequenceSettings: Sendable {
    public let runsAfterConnectingKey: String
    public let gapKey: String

    public init(runsAfterConnectingKey: String, gapKey: String) {
        self.runsAfterConnectingKey = runsAfterConnectingKey
        self.gapKey = gapKey
    }

    public static let standard = OpeningSequenceSettings(
        runsAfterConnectingKey: "bike.openingSequence.runsAfterConnecting",
        gapKey: "bike.openingSequence.gapMilliseconds"
    )

    func runsAfterConnecting(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: runsAfterConnectingKey)
    }

    func gapMilliseconds(in defaults: UserDefaults) -> Int {
        let stored = defaults.object(forKey: gapKey) as? Int ?? OpeningSequence.defaultGapMilliseconds
        return OpeningSequence.clampedGap(milliseconds: stored)
    }
}

// The sequence's records, frozen when they are shown or about to be sent, so that exactly these bytes go out.
public struct OpeningSequencePlan: Hashable, Sendable {
    public let steps: [BikeWritePlan]
    public let gap: Duration
    public let phoneStatus: ResolvedPhoneStatus

    public init?(gapMilliseconds: Int, phoneStatus: ResolvedPhoneStatus = .standard, at date: Date, calendar: Calendar = .current) {
        var steps: [BikeWritePlan] = []
        for step in OpeningSequence.steps {
            guard let plan = BikeWritePlan(step: step, phoneStatus: phoneStatus.status, at: date, calendar: calendar) else { return nil }
            steps.append(plan)
        }
        self.steps = steps
        self.phoneStatus = phoneStatus
        gap = .milliseconds(OpeningSequence.clampedGap(milliseconds: gapMilliseconds))
    }

    public var records: [BikeWriteRecord] {
        steps.flatMap(\.records)
    }

    public var gapMilliseconds: Int {
        Int((gap.timeInterval * 1000).rounded())
    }
}

public enum OpeningSequenceTrigger: String, Hashable, Sendable, Codable {
    case automatic
    case button
}

public enum OpeningSequenceProgress: Hashable, Sendable {
    case notRun
    case waiting
    case sending(BikeWriteStep, repeat: Int)
    case finished
    case stopped(String)

    public var isActive: Bool {
        switch self {
        case .waiting, .sending: true
        case .notRun, .finished, .stopped: false
        }
    }

    public var text: String {
        switch self {
        case .notRun: "Not run"
        case .waiting: "Waiting"
        case .sending(let step, let repeatNumber): "Sending \(Self.label(step, repeat: repeatNumber))"
        case .finished: "Finished"
        case .stopped(let reason): "Stopped: \(BLEBikeService.withoutFinalPeriod(reason))"
        }
    }

    // "X 2 of 3" for a repeated X, otherwise the step's code.
    public static func label(_ step: BikeWriteStep, repeat repeatNumber: Int) -> String {
        step == .phoneStatus ? "\(step.code) \(repeatNumber) of \(BikeWriteStep.phoneStatusRepeats)" : step.code
    }
}

public enum OpeningSequenceTiming: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case unknown
    case beforeStart
    case withStart
    case afterStart

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unknown: "Unknown"
        case .beforeStart: "Before START"
        case .withStart: "With START"
        case .afterStart: "After START"
        }
    }
}

// What the greeting said, as a choice so that no name is ever typed in.
public enum OpeningSequenceGreetingContent: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case unknown
    case appText
    case anotherName
    case none

    public var id: Self { self }

    public var title: String {
        switch self {
        case .unknown: "Unknown"
        case .appText: "Kestrel's last M text"
        case .anotherName: "Another name"
        case .none: "None"
        }
    }
}

public struct OpeningSequenceSighting: Hashable, Sendable, Codable {
    public var answer = BikeTrialAnswer.unknown
    public var timing = OpeningSequenceTiming.unknown

    public init(answer: BikeTrialAnswer = .unknown, timing: OpeningSequenceTiming = .unknown) {
        self.answer = answer
        self.timing = timing
    }
}

// What the owner saw on the cluster during one opening sequence, ticked by hand.
public struct OpeningSequenceObservation: Hashable, Sendable, Codable {
    public var connectionMessage = OpeningSequenceSighting()
    public var greeting = OpeningSequenceSighting()
    public var greetingWithoutM = BikeTrialAnswer.unknown
    public var greetingContent = OpeningSequenceGreetingContent.unknown
    public var bluetoothIcon = OpeningSequenceSighting()
    public var batteryIndicator = OpeningSequenceSighting()
    // Prompt 3.8: what the dash showed for the sequence's X values. Optional so that notes without it still
    // decode; nil means every answer is unknown.
    public var phoneStatus: PhoneStatusObservation?

    public init(
        connectionMessage: OpeningSequenceSighting = .init(),
        greeting: OpeningSequenceSighting = .init(),
        greetingWithoutM: BikeTrialAnswer = .unknown,
        greetingContent: OpeningSequenceGreetingContent = .unknown,
        bluetoothIcon: OpeningSequenceSighting = .init(),
        batteryIndicator: OpeningSequenceSighting = .init(),
        phoneStatus: PhoneStatusObservation? = nil
    ) {
        self.connectionMessage = connectionMessage
        self.greeting = greeting
        self.greetingWithoutM = greetingWithoutM
        self.greetingContent = greetingContent
        self.bluetoothIcon = bluetoothIcon
        self.batteryIndicator = batteryIndicator
        self.phoneStatus = phoneStatus
    }
}

// One opening sequence in one connection.
public struct OpeningSequenceRun: Hashable, Sendable {
    public let trigger: OpeningSequenceTrigger
    public let gap: Duration
    public let repeatGap: Duration
    public let requestedAt: Date
    public internal(set) var progress = OpeningSequenceProgress.waiting
    public internal(set) var observation = OpeningSequenceObservation()
    // The X values, resolved once when the sequence's records were built.
    public internal(set) var phoneStatus: ResolvedPhoneStatus?
}

extension BLEBikeService {
    public var openingSequenceProgress: OpeningSequenceProgress {
        trialSessions.last?.openingSequence?.progress ?? .notRun
    }

    public var isOpeningSequenceActive: Bool {
        openSession?.openingSequence?.progress.isActive == true
    }

    public var canRunOpeningSequence: Bool {
        openingSequenceRefusal == nil
    }

    public var openingSequenceGapMilliseconds: Int {
        openingSequenceSettings.gapMilliseconds(in: defaults)
    }

    public var phoneStatusGapMilliseconds: Int {
        Int((phoneStatusGap.timeInterval * 1000).rounded())
    }

    // The records the button's confirmation shows, with H for now and X from the settings, read once here.
    // Nil when the sequence may not run.
    public func openingSequencePlan() -> OpeningSequencePlan? {
        guard canRunOpeningSequence else { return nil }
        return OpeningSequencePlan(gapMilliseconds: openingSequenceGapMilliseconds, phoneStatus: resolvedPhoneStatus(), at: clock.now())
    }

    public func runOpeningSequence(_ plan: OpeningSequencePlan) {
        startOpeningSequence(.button, plan: plan)
    }

    public func setOpeningSequenceObservation(_ observation: OpeningSequenceObservation, inSession id: Int) {
        guard let index = trialSessions.firstIndex(where: { $0.id == id }), trialSessions[index].openingSequence != nil else { return }
        trialSessions[index].openingSequence?.observation = observation
    }

    var openingSequenceRefusal: String? {
        guard isActive else { return "the real bike source is not selected" }
        guard phase == .connected, let session = openSession else { return "the bike is not connected with notify on 5501 confirmed" }
        if let run = session.openingSequence {
            switch run.progress {
            case .waiting, .sending: return "it is already running in this connection"
            case .finished: return "it already ran in this connection"
            case .stopped, .notRun: return "it stopped earlier in this connection. Reconnect to run it again"
            }
        }
        guard session.haltReason == nil else { return "the write trial stopped after an earlier error" }
        guard sendingStep == nil else { return "a write-trial step is being sent" }
        guard activeWindow == nil else { return "a write-trial listening window is open" }
        guard session.stepsSent.isEmpty else { return "write-trial steps were already sent in this connection" }
        return nil
    }

    func startOpeningSequence(_ trigger: OpeningSequenceTrigger, plan: OpeningSequencePlan?) {
        if let reason = openingSequenceRefusal {
            log(.event, "Opening sequence not started: \(reason). Nothing was sent.")
            return
        }
        guard let session = openSession else { return }
        let gapMilliseconds = plan?.gapMilliseconds ?? openingSequenceGapMilliseconds
        let run = OpeningSequenceRun(trigger: trigger, gap: .milliseconds(gapMilliseconds), repeatGap: phoneStatusGap, requestedAt: clock.now())
        updateOpenSession { $0.openingSequence = run }
        let who = trigger == .automatic ? "after connecting" : "from the button"
        log(.event, "Opening sequence started \(who): V, X x3, START, H, \(gapMilliseconds) ms apart, X repeats \(phoneStatusGapMilliseconds) ms apart. M is not part of it.")
        linkObserver?(.openingSequenceStarted)
        sequenceTask = Task { [weak self] in
            await self?.performOpeningSequence(plan, session: session.id, startedAt: session.startedAt, gapMilliseconds: gapMilliseconds)
        }
    }

    private func performOpeningSequence(_ frozen: OpeningSequencePlan?, session id: Int, startedAt: Date, gapMilliseconds: Int) async {
        let wait = startedAt.addingTimeInterval(OpeningSequence.delayAfterNotify.timeInterval).timeIntervalSince(clock.now())
        if wait > 0 {
            guard await pause(.milliseconds(Int((wait * 1000).rounded(.up))), session: id) else { return }
        }
        // The automatic sequence reads the settings and the phone's network here, once per connection.
        guard let plan = frozen ?? OpeningSequencePlan(gapMilliseconds: gapMilliseconds, phoneStatus: resolvedPhoneStatus(), at: clock.now()) else {
            let reason = "the time record could not be built from the clock"
            stopOpeningSequence(reason)
            linkObserver?(.openingSequenceFailed(reason))
            return
        }
        updateOpenSession { $0.openingSequence?.phoneStatus = plan.phoneStatus }
        log(.event, "Opening sequence phone status: \(plan.phoneStatus.logText)", bytes: plan.phoneStatus.status.bytes)
        for (stepIndex, stepPlan) in plan.steps.enumerated() {
            if stepIndex > 0 {
                guard await pause(plan.gap, session: id) else { return }
            }
            for (index, record) in stepPlan.records.enumerated() {
                if index > 0 {
                    guard await pause(phoneStatusGap, session: id) else { return }
                }
                updateOpenSession { $0.openingSequence?.progress = .sending(stepPlan.step, repeat: index + 1) }
                do {
                    try write(record, origin: .openingSequence)
                } catch {
                    let reason = "\(OpeningSequenceProgress.label(stepPlan.step, repeat: index + 1)) not sent. \(error.message)"
                    stopOpeningSequence(reason)
                    linkObserver?(.openingSequenceFailed(reason))
                    return
                }
            }
            if let networkClass = stepPlan.sentNetworkClass {
                updateOpenSession { $0.networkClassesSent.append(networkClass) }
            }
        }
        updateOpenSession { $0.openingSequence?.progress = .finished }
        sequenceTask = nil
        log(.event, "Opening sequence finished: V, X x3, START and H sent once each")
        linkObserver?(.openingSequenceFinished)
    }

    // Waits, then reports whether the sequence may go on. A drop or a cancel ends it with nothing more sent.
    private func pause(_ duration: Duration, session id: Int) async -> Bool {
        do {
            try await clock.sleep(duration)
        } catch {
            return false
        }
        guard !Task.isCancelled, openSession?.id == id, openSession?.openingSequence?.progress.isActive == true else { return false }
        guard isActive, phase == .connected else {
            stopOpeningSequence("the bike is no longer connected")
            return false
        }
        return true
    }

    func stopOpeningSequence(_ reason: String) {
        sequenceTask?.cancel()
        sequenceTask = nil
        guard openSession?.openingSequence?.progress.isActive == true else { return }
        updateOpenSession { $0.openingSequence?.progress = .stopped(reason) }
        log(.event, "Opening sequence stopped: \(BLEBikeService.withoutFinalPeriod(reason)). Nothing further was sent.")
    }
}
