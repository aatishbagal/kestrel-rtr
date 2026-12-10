import BikeKit
import BikeProtocol
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// The traffic log and the write trial sessions as a JSON file, written only when the share sheet asks for
// it. Bytes that may identify the bike are left out unless the developer turns redaction off. Unique ID
// bytes are masked as XX before they reach the log, so they never appear, whatever the setting. Entries are
// sorted by time; sequence keeps the order they reached the log in.
nonisolated struct CaptureExport: Transferable {
    struct Document: Codable, Equatable {
        struct Entry: Codable, Equatable {
            let sequence: Int
            let timestamp: Date
            let direction: PacketCapture.Direction
            let source: PacketCapture.Origin
            let synthetic: Bool
            let hex: String?
            let byteCount: Int?
            let redacted: Bool
            let note: String
            let ownerMarker: OwnerMarker?
        }

        struct App: Codable, Equatable {
            let version: String
            let build: String
        }

        struct WriteTrialSession: Codable, Equatable {
            struct Write: Codable, Equatable {
                let step: String
                let hex: String
                let time: Date
                let characteristic: String
                let sent: Bool
                let outcome: String
                let openingSequence: Bool
            }

            struct Window: Codable, Equatable {
                let window: Int
                let afterStep: String
                let openedAt: Date
                let closedAt: Date?
                let cutShort: Bool
            }

            struct Chunk: Codable, Equatable {
                let hex: String?
                let byteCount: Int
                let time: Date
                let window: Int?
                let redacted: Bool
            }

            struct Field: Codable, Equatable {
                let tag: String
                let value: String
                let rawHex: String?
                let redacted: Bool
                let updatedAt: Date
            }

            struct OwnerNote: Codable, Equatable {
                let step: String
                let bluetoothIconOnCluster: BikeTrialAnswer
                let telemetryStarted: BikeTrialAnswer
                let connectionMessageOnCluster: BikeTrialAnswer
                let greetingOnCluster: BikeTrialAnswer
                let batteryIndicatorOnCluster: BikeTrialAnswer
                // Prompt 3.8, additive.
                var bluetoothIconSeenAfter: BluetoothIconMoment? = nil
            }

            // Prompt 3.8: the X values one send carried, and where they came from. Only the class is kept from the
            // phone's network, never the technology or the carrier.
            struct PhoneStatusValues: Codable, Equatable {
                let hex: String
                let signal: Int
                let battery: Int
                let networkClass: UInt8
                let signalSource: ResolvedPhoneStatus.Source
                let networkClassSource: ResolvedPhoneStatus.Source
                let signalBarsSetting: ClusterSignalBarsSetting
                let networkTypeSetting: ClusterNetworkTypeSetting
                let fiveGPolicy: FiveGNetworkPolicy
            }

            struct PhoneStatusNotes: Codable, Equatable {
                let dashShowsSignalBars: ClusterSignalBarsSighting
                let dashShowsNetworkType: ClusterNetworkTypeSighting
                let bluetoothIconSeenAfter: BluetoothIconMoment
            }

            // One tap of the Developer screen's phone status test.
            struct PhoneStatusTest: Codable, Equatable {
                let test: Int
                let time: Date
                let hex: String
                let signal: Int
                let battery: Int
                let networkClass: UInt8
                let sent: Bool
                let outcome: String
                let ownerNotes: PhoneStatusNotes
            }

            // Present only for a connection in which a rider name was sent from Settings. Never holds the name.
            struct RiderNameNotes: Codable, Equatable {
                let greetingAfterM: RiderNameGreeting
                let greetingMatchesName: BikeTrialAnswer
            }

            struct OpeningSequence: Codable, Equatable {
                struct Send: Codable, Equatable {
                    let record: String
                    let hex: String
                    let time: Date
                    let secondsSinceNotify: Double
                    let sent: Bool
                }

                struct Sighting: Codable, Equatable {
                    let seen: BikeTrialAnswer
                    let timing: OpeningSequenceTiming
                }

                struct OwnerNotes: Codable, Equatable {
                    let connectionMessageOnCluster: Sighting
                    let greetingOnCluster: Sighting
                    let greetingShows: OpeningSequenceGreetingContent
                    let greetingWithoutM: BikeTrialAnswer
                    let bluetoothIconOnCluster: Sighting
                    let batteryIndicatorOnCluster: Sighting
                    // Prompt 3.8, additive.
                    var phoneStatus: PhoneStatusNotes? = nil
                }

                let trigger: OpeningSequenceTrigger
                let gapMilliseconds: Int
                let phoneStatusRepeatGapMilliseconds: Int
                let delayAfterNotifyMilliseconds: Int
                let result: String
                let sends: [Send]
                let ownerNotes: OwnerNotes
                // Prompt 3.8, additive: the values the three X writes carried.
                var phoneStatus: PhoneStatusValues? = nil
            }

            struct StreamHealth: Codable, Equatable {
                struct RateSample: Codable, Equatable {
                    let time: Date
                    let recordsPerSecond: Double
                }

                struct Stall: Codable, Equatable {
                    let silentSince: Date
                    let noticedAt: Date
                    let endedAt: Date?
                }

                let startSentAt: Date
                let firstRecordAt: Date?
                let secondsFromStartToFirstRecord: Double?
                let records: Int
                let recordsPerSecondOverLast5Seconds: [RateSample]
                let stalls: [Stall]
            }

            let session: Int
            let source: PacketCapture.Origin
            let app: App
            let startedAt: Date
            let endedAt: Date?
            let connectedSeconds: Double
            let lastRecordAt: Date?
            let secondsFromLastRecordToDisconnect: Double?
            let defaultGapMilliseconds: Int
            let usedGapMilliseconds: Int?
            let networkClassSent: [UInt8]
            let writes: [Write]
            let windows: [Window]
            let received: [Chunk]
            let receivedDroppedOverLimit: Int
            let decodedFields: [Field]
            let ownerNotes: [OwnerNote]
            let stoppedBecause: String?
            let disconnectReason: String?
            let runOpeningSequenceAfterConnecting: Bool
            let openingSequence: OpeningSequence?
            let streamHealth: StreamHealth?
            var riderNameNotes: RiderNameNotes? = nil
            // Prompt 3.8, additive. Present only for a connection with a Developer phone status test.
            var phoneStatusTests: [PhoneStatusTest]? = nil
        }

        struct ConnectionManager: Codable, Equatable {
            struct StateChange: Codable, Equatable {
                let time: Date
                let state: String
                let cause: String
            }

            struct Connection: Codable, Equatable {
                let connection: Int
                let kind: BikeConnectionManager.ConnectionTiming.Kind
                let requestedAt: Date
                let linkedAt: Date?
                let discoveredAt: Date?
                let notifyAt: Date?
                let startSentAt: Date?
                let firstRecordAt: Date?
                let lastRecordAt: Date?
                let endedAt: Date?
                let secondsRequestToLink: Double?
                let secondsLinkToDiscovery: Double?
                let secondsDiscoveryToNotify: Double?
                let secondsStartToFirstRecord: Double?
                let secondsConnected: Double?
                let secondsFromLastRecordToDisconnect: Double?
                let endedBecause: String?
            }

            let notifyTimeoutSeconds: Double
            let pairingNotifyTimeoutSeconds: Double
            let pairingPromptDelaySeconds: Double
            let noDataTimeoutSeconds: Double
            let minimumReconnectDelaySeconds: Double
            let states: [StateChange]
            let connections: [Connection]
        }

        // True only when every entry came from the mock.
        let synthetic: Bool
        let containsRealBikeData: Bool
        let identifiersRedacted: Bool
        let exportedAt: Date
        let app: App
        let source: PacketCapture.Origin
        let entries: [Entry]
        let writeTrial: [WriteTrialSession]
        let connectionManager: ConnectionManager?
    }

    let entries: [PacketCapture.Entry]
    var redactsIdentifiers = true
    var exportedAt = Date.now
    var source = BikeSource.mock
    var trialSessions: [BikeWriteTrialSession] = []
    var connectionHistory: [BikeConnectionManager.StateChange] = []
    var connectionTimings: [BikeConnectionManager.ConnectionTiming] = []
    var app = Document.App(
        version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
        build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
    )

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { export in
            SentTransferredFile(try export.write())
        }
    }

    var fileName: String {
        let stamp = exportedAt.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
            timeZone: .current,
            calendar: Calendar(identifier: .gregorian)
        ))
        let kind = containsRealBikeData ? "real bike capture" : "capture"
        return "Kestrel \(kind) \(stamp).json"
    }

    private var containsRealBikeData: Bool {
        entries.contains { !$0.isSynthetic } || !trialSessions.isEmpty
    }

    var document: Document {
        Document(
            synthetic: !containsRealBikeData,
            containsRealBikeData: containsRealBikeData,
            identifiersRedacted: redactsIdentifiers,
            exportedAt: exportedAt,
            app: app,
            source: source == .mock ? .mock : .realBike,
            entries: entries.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.map { entry in
                let redacted = redactsIdentifiers && entry.isIdentifying
                return Document.Entry(
                    sequence: entry.id,
                    timestamp: entry.date,
                    direction: entry.direction,
                    source: entry.origin,
                    synthetic: entry.isSynthetic,
                    hex: redacted ? nil : entry.bytes.map { BikeIdentifierMask.hex($0, masking: entry.maskedOffsets) },
                    byteCount: entry.bytes?.count,
                    redacted: redacted,
                    note: entry.note,
                    ownerMarker: entry.marker
                )
            },
            writeTrial: trialSessions.map(exported),
            connectionManager: exportedConnectionManager
        )
    }

    // States and timings carry no identifiers: causes are the same notes the traffic log shows.
    private var exportedConnectionManager: Document.ConnectionManager? {
        guard !connectionHistory.isEmpty || !connectionTimings.isEmpty else { return nil }
        return .init(
            notifyTimeoutSeconds: Double(Self.milliseconds(BikeConnectionManager.notifyTimeout)) / 1000,
            pairingNotifyTimeoutSeconds: Double(Self.milliseconds(BikeConnectionManager.pairingNotifyTimeout)) / 1000,
            pairingPromptDelaySeconds: Double(Self.milliseconds(BikeConnectionManager.pairingPromptDelay)) / 1000,
            noDataTimeoutSeconds: Double(Self.milliseconds(BikeConnectionManager.noDataTimeout)) / 1000,
            minimumReconnectDelaySeconds: Double(Self.milliseconds(BikeConnectionManager.minimumReconnectDelay)) / 1000,
            states: connectionHistory.map { .init(time: $0.date, state: $0.state.summary, cause: $0.cause) },
            connections: connectionTimings.map { timing in
                .init(
                    connection: timing.id,
                    kind: timing.kind,
                    requestedAt: timing.requestedAt,
                    linkedAt: timing.linkedAt,
                    discoveredAt: timing.discoveredAt,
                    notifyAt: timing.notifyAt,
                    startSentAt: timing.startSentAt,
                    firstRecordAt: timing.firstRecordAt,
                    lastRecordAt: timing.lastRecordAt,
                    endedAt: timing.endedAt,
                    secondsRequestToLink: Self.seconds(from: timing.requestedAt, to: timing.linkedAt),
                    secondsLinkToDiscovery: Self.seconds(from: timing.linkedAt, to: timing.discoveredAt),
                    secondsDiscoveryToNotify: Self.seconds(from: timing.discoveredAt, to: timing.notifyAt),
                    secondsStartToFirstRecord: Self.seconds(from: timing.startSentAt, to: timing.firstRecordAt),
                    secondsConnected: Self.seconds(from: timing.notifyAt, to: timing.notifyAt == nil ? nil : timing.endedAt ?? exportedAt),
                    secondsFromLastRecordToDisconnect: Self.seconds(from: timing.lastRecordAt, to: timing.endedAt),
                    endedBecause: timing.endNote
                )
            }
        )
    }

    private static func seconds(from start: Date?, to end: Date?) -> Double? {
        guard let start, let end else { return nil }
        return roundedSeconds(end.timeIntervalSince(start))
    }

    private func exported(_ session: BikeWriteTrialSession) -> Document.WriteTrialSession {
        Document.WriteTrialSession(
            session: session.id,
            source: .realBike,
            app: app,
            startedAt: session.startedAt,
            endedAt: session.endedAt,
            connectedSeconds: (session.connectedSeconds(at: exportedAt) * 1000).rounded() / 1000,
            lastRecordAt: session.lastRecordAt,
            secondsFromLastRecordToDisconnect: session.secondsFromLastRecordToDisconnect.map(Self.roundedSeconds),
            defaultGapMilliseconds: OpeningSequence.defaultGapMilliseconds,
            usedGapMilliseconds: session.openingSequence.map { Self.milliseconds($0.gap) },
            networkClassSent: session.networkClassesSent.map(\.rawValue),
            writes: session.writes.map {
                .init(
                    step: $0.step.code,
                    hex: $0.maskedHex,
                    time: $0.date,
                    characteristic: $0.characteristic,
                    sent: $0.accepted,
                    outcome: $0.outcome,
                    openingSequence: $0.origin == .openingSequence
                )
            },
            windows: session.windows.map {
                .init(window: $0.id, afterStep: $0.step.code, openedAt: $0.startedAt, closedAt: $0.closedAt, cutShort: $0.endedEarly)
            },
            received: session.received.map { chunk in
                let redacted = redactsIdentifiers && chunk.isIdentifying
                return .init(hex: redacted ? nil : chunk.maskedHex, byteCount: chunk.bytes.count, time: chunk.receivedAt, window: chunk.window, redacted: redacted)
            },
            receivedDroppedOverLimit: session.droppedChunks,
            decodedFields: session.decoded.values.sorted { $0.tag.rawValue < $1.tag.rawValue }.map { field in
                let redacted = redactsIdentifiers && field.isIdentifying
                return .init(
                    tag: N112Record.tagHex(field.tag),
                    value: field.value,
                    rawHex: redacted ? nil : field.maskedHex,
                    redacted: redacted,
                    updatedAt: field.updatedAt
                )
            },
            ownerNotes: session.manualStepsSent.sorted().map { step in
                let observation = session.observations[step] ?? BikeTrialObservation()
                return .init(
                    step: step.code,
                    bluetoothIconOnCluster: observation.bluetoothIcon,
                    telemetryStarted: observation.telemetryStarted,
                    connectionMessageOnCluster: observation.connectionMessage,
                    greetingOnCluster: observation.greeting,
                    batteryIndicatorOnCluster: observation.batteryIndicator,
                    bluetoothIconSeenAfter: observation.bluetoothIconSeenAfter ?? .unknown
                )
            },
            stoppedBecause: session.haltReason,
            disconnectReason: session.disconnectReason,
            runOpeningSequenceAfterConnecting: session.runsOpeningSequenceAfterConnecting,
            openingSequence: session.openingSequence.map { exported($0, in: session) },
            streamHealth: session.streamHealth.map(exported),
            riderNameNotes: session.riderNameObservation.map { .init(greetingAfterM: $0.greetingAfterM, greetingMatchesName: $0.greetingMatchesName) },
            phoneStatusTests: session.phoneStatusTests.isEmpty ? nil : session.phoneStatusTests.map { test in
                .init(
                    test: test.id,
                    time: test.date,
                    hex: test.hex,
                    signal: test.status.signal,
                    battery: test.status.battery,
                    networkClass: test.status.networkClass.rawValue,
                    sent: test.accepted,
                    outcome: test.outcome,
                    ownerNotes: .init(test.observation)
                )
            }
        )
    }

    private func exported(_ run: OpeningSequenceRun, in session: BikeWriteTrialSession) -> Document.WriteTrialSession.OpeningSequence {
        var repeats: [BikeWriteStep: Int] = [:]
        let sends = session.writes.filter { $0.origin == .openingSequence }.map { write in
            repeats[write.step, default: 0] += 1
            return Document.WriteTrialSession.OpeningSequence.Send(
                record: OpeningSequenceProgress.label(write.step, repeat: repeats[write.step] ?? 1),
                hex: write.maskedHex,
                time: write.date,
                secondsSinceNotify: Self.roundedSeconds(write.date.timeIntervalSince(session.startedAt)),
                sent: write.accepted
            )
        }
        let notes = run.observation
        return .init(
            trigger: run.trigger,
            gapMilliseconds: Self.milliseconds(run.gap),
            phoneStatusRepeatGapMilliseconds: Self.milliseconds(run.repeatGap),
            delayAfterNotifyMilliseconds: Self.milliseconds(OpeningSequence.delayAfterNotify),
            result: run.progress.text,
            sends: sends,
            ownerNotes: .init(
                connectionMessageOnCluster: .init(notes.connectionMessage),
                greetingOnCluster: .init(notes.greeting),
                greetingShows: notes.greetingContent,
                greetingWithoutM: notes.greetingWithoutM,
                bluetoothIconOnCluster: .init(notes.bluetoothIcon),
                batteryIndicatorOnCluster: .init(notes.batteryIndicator),
                phoneStatus: .init(notes.phoneStatus ?? PhoneStatusObservation())
            ),
            phoneStatus: run.phoneStatus.map(Document.WriteTrialSession.PhoneStatusValues.init)
        )
    }

    private func exported(_ health: BikeStreamHealth) -> Document.WriteTrialSession.StreamHealth {
        .init(
            startSentAt: health.startSentAt,
            firstRecordAt: health.firstRecordAt,
            secondsFromStartToFirstRecord: health.secondsToFirstRecord.map(Self.roundedSeconds),
            records: health.recordCount,
            recordsPerSecondOverLast5Seconds: health.rateSamples.map { .init(time: $0.date, recordsPerSecond: ($0.recordsPerSecond * 10).rounded() / 10) },
            stalls: health.stalls.map { .init(silentSince: $0.silentSince, noticedAt: $0.noticedAt, endedAt: $0.endedAt) }
        )
    }

    private static func roundedSeconds(_ seconds: TimeInterval) -> Double {
        (seconds * 1000).rounded() / 1000
    }

    private static func milliseconds(_ duration: Duration) -> Int {
        let parts = duration.components
        return Int(parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000)
    }

    func data() throws -> Data {
        try Self.encoder.encode(document)
    }

    func write() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Captures", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: fileName, directoryHint: .notDirectory)
        try data().write(to: url, options: .atomic)
        return url
    }

    static let timestampStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current)

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(timestampStyle))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: timestampStyle)
        }
        return decoder
    }()
}

nonisolated extension CaptureExport.Document.WriteTrialSession.OpeningSequence.Sighting {
    init(_ sighting: OpeningSequenceSighting) {
        self.init(seen: sighting.answer, timing: sighting.timing)
    }
}

nonisolated extension CaptureExport.Document.WriteTrialSession.PhoneStatusNotes {
    init(_ observation: PhoneStatusObservation) {
        self.init(
            dashShowsSignalBars: observation.signalBars,
            dashShowsNetworkType: observation.networkType,
            bluetoothIconSeenAfter: observation.bluetoothIconSeenAfter
        )
    }
}

nonisolated extension CaptureExport.Document.WriteTrialSession.PhoneStatusValues {
    init(_ resolved: ResolvedPhoneStatus) {
        self.init(
            hex: Packet.hex(resolved.status.bytes),
            signal: resolved.status.signal,
            battery: resolved.status.battery,
            networkClass: resolved.status.networkClass.rawValue,
            signalSource: resolved.signalSource,
            networkClassSource: resolved.networkClassSource,
            signalBarsSetting: resolved.signalBars,
            networkTypeSetting: resolved.networkType,
            fiveGPolicy: resolved.fiveGPolicy
        )
    }
}
