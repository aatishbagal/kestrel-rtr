import BikeKit
import BikeProtocol
import SwiftUI

// Rows for the Developer screen's list: the source switch, the Bluetooth trial and the guarded write trial.
struct RealBikeSection: View {
    let bike: BLEBikeService

    @AppStorage(SettingsKeys.bikeSource) private var source = BikeSource.real
    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    var body: some View {
        SettingsGroup("Real bike (experimental)") {
            Picker("Source", selection: $source) {
                ForEach(BikeSource.allCases) { source in
                    Text(source.title).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .settingsRowHeight()
            .sensoryFeedback(trigger: source) { _, _ in
                isHapticsEnabled ? .selection : nil
            }
            Text("This build listens, and writes to the bike only through the opening sequence and the write trial below: the approved records, to 5502, without response.")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .padding(.bottom, 8)
            if let fallback = BikeConnectionText.demoFallbackNote(source: source, radio: bike.radioState) {
                note(fallback)
            }
            if source == .real {
                realControls
            }
        }
        .kestrelListRow()

        if source == .real {
            OpeningSequenceBlock(bike: bike)
                .kestrelListRow()
            OwnerMarkersBlock(bike: bike)
                .kestrelListRow()
            if !bike.advertisements.isEmpty, bike.phase == .idle {
                foundBikes
                    .kestrelListRow()
            }
            if !bike.gattTable.isEmpty {
                gattTable
                    .kestrelListRow()
            }
            if bike.hasReadInfo {
                infoReadings
                    .kestrelListRow()
            }
            if let session = bike.trialSessions.last, let health = session.streamHealth {
                StreamHealthBlock(session: session, health: health)
                    .kestrelListRow()
            }
            if bike.isWriteTrialAvailable {
                WriteTrialBlock(bike: bike)
                    .kestrelListRow()
            }
            if bike.trialSessions.contains(where: WriteTrialResults.hasNotes) {
                WriteTrialResults(bike: bike)
                    .kestrelListRow()
            }
            if bike.phase == .connected || !bike.fields.isEmpty {
                decodedFields
                    .kestrelListRow()
                unparsedBytes
                    .kestrelListRow()
            }
        }
    }

    @ViewBuilder
    private var realControls: some View {
        SettingsRow("Bluetooth") {
            Text(BLEBikeService.describe(bike.radioState))
        }
        SettingsRow("Connection") {
            Text(connectionText)
                .foregroundStyle(bike.phase == .connected ? Color.bone : Color.boneSecondary)
        }
        if let session = bike.trialSessions.last {
            SettingsRow(session.isOpen ? "Connected for" : "Last connection") {
                if session.isOpen {
                    Text(timerInterval: session.startedAt...Date.distantFuture, countsDown: false)
                        .monospacedDigit()
                } else {
                    Text(Duration.seconds(session.connectedSeconds()).formatted(.time(pattern: .minuteSecond)))
                        .monospacedDigit()
                }
            }
        }
        if let cause = bike.lastDisconnectCause {
            note("Last disconnect: \(cause.note)")
        }
        if bike.radioState == .unsupported {
            note("Bluetooth unavailable. This device has no Bluetooth radio Kestrel can use, such as the Simulator.")
        } else if bike.radioState == .unauthorized {
            note("Bluetooth is not allowed for Kestrel. Allow it in the Settings app.")
        } else if bike.radioState == .poweredOff {
            note("Bluetooth is off. Turn it on in Control Center.")
        }
        if let failure = bike.failure {
            note(failure)
        }
        if bike.connectionMode == .automatic {
            note("This connection belongs to Connect automatically. Disconnect or Stop pauses it until you press Reconnect in Settings.")
        }
        if bike.isScanning {
            ActionRow("Stop scan", action: bike.stopScan)
        } else {
            ActionRow("Scan", action: bike.scan)
                .disabled(bike.radioState != .poweredOn || bike.phase != .idle)
        }
        ActionRow("Reconnect", action: bike.reconnect)
            .disabled(bike.radioState != .poweredOn || bike.phase != .idle || bike.rememberedPeripheral == nil)
        ActionRow("Read info", action: bike.readInfo)
            .disabled(bike.phase != .connected || bike.isReadingInfo)
        ActionRow("Disconnect", action: bike.disconnect)
            .disabled(bike.phase == .idle)
    }

    private var foundBikes: some View {
        SettingsGroup("Found bikes") {
            ForEach(bike.advertisements) { advertisement in
                Button {
                    bike.connect(to: advertisement)
                } label: {
                    SettingsRow("Connect \(advertisement.maskedName)") {
                        Text("\(advertisement.rssi) dBm")
                            .monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Connects and listens, sending nothing")
            }
        }
    }

    private var gattTable: some View {
        SettingsGroup("GATT table") {
            ForEach(bike.gattTable, id: \.uuid) { service in
                VStack(alignment: .leading, spacing: 4) {
                    Text(service.uuid)
                        .font(.kestrelMeta.monospaced())
                    ForEach(service.characteristics, id: \.uuid) { characteristic in
                        Text("\(characteristic.uuid)  \(characteristic.properties.summary)")
                            .font(.kestrelMeta.monospaced())
                            .foregroundStyle(Color.boneSecondary)
                    }
                }
                .padding(.vertical, 6)
                .textSelection(.enabled)
            }
        }
    }

    private var infoReadings: some View {
        SettingsGroup("Device info") {
            if bike.infoReadings.isEmpty {
                note(bike.isReadingInfo ? "Reading" : "Nothing readable was found.")
            }
            ForEach(bike.infoReadings) { reading in
                VStack(alignment: .leading, spacing: 4) {
                    Text(reading.name)
                    switch reading.result {
                    case .success(let bytes) where reading.isIdentifying:
                        Text(BikeIdentifierMask.maskedText(BLEBikeService.printableASCII(bytes) ?? Packet.hex(bytes)))
                            .font(.kestrelMeta.monospaced())
                            .foregroundStyle(Color.boneSecondary)
                    case .success(let bytes):
                        if let text = BLEBikeService.printableASCII(bytes) {
                            Text("\"\(text)\"")
                                .font(.kestrelSecondaryLabel)
                                .foregroundStyle(Color.boneSecondary)
                        }
                        HexDump(bytes: bytes)
                            .foregroundStyle(Color.boneSecondary)
                    case .failure(let error):
                        Text("Failed: \(error.message)")
                            .font(.kestrelSecondaryLabel)
                            .foregroundStyle(Color.boneSecondary)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private var decodedFields: some View {
        SettingsGroup("Decoded fields") {
            if bike.fields.isEmpty {
                note("Nothing decoded yet. The bike stays quiet until the phone sends its opening sequence.")
            }
            ForEach(bike.fields.values.sorted { $0.tag.rawValue < $1.tag.rawValue }) { field in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(field.value)
                        Spacer(minLength: 8)
                        Text(field.updatedAt, format: PacketLogRow.timeFormat)
                            .font(.kestrelMeta)
                            .monospacedDigit()
                            .foregroundStyle(Color.boneSecondary)
                    }
                    if field.isIdentifying {
                        Text("\(field.bytes.count) bytes hidden")
                            .font(.kestrelMeta)
                            .foregroundStyle(Color.boneSecondary)
                    } else {
                        HexDump(bytes: field.bytes)
                            .foregroundStyle(Color.boneSecondary)
                    }
                    if let watched = bike.watchedValues[field.tag] {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Value \(watched.hex)")
                            Spacer(minLength: 8)
                            Text("Since \(watched.changedAt.formatted(PacketLogRow.timeFormat))")
                                .monospacedDigit()
                        }
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                    }
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var unparsedBytes: some View {
        SettingsGroup("Unparsed bytes") {
            if bike.unparsed.isEmpty {
                note("None so far.")
            }
            ForEach(bike.unparsed.reversed()) { run in
                VStack(alignment: .leading, spacing: 4) {
                    Text(run.receivedAt, format: PacketLogRow.timeFormat)
                        .font(.kestrelMeta)
                        .monospacedDigit()
                        .foregroundStyle(Color.boneSecondary)
                    HexDump(bytes: run.bytes)
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.kestrelSecondaryLabel)
            .foregroundStyle(Color.boneSecondary)
            .padding(.vertical, 6)
    }

    private var connectionText: String {
        let name = bike.connectedName.map { " · \($0)" } ?? ""
        let mode = switch bike.connectionMode {
        case .automatic: " · automatic"
        case .pairing: " · pairing"
        case .manual, nil: ""
        }
        return switch bike.phase {
        case .idle: bike.isScanning ? "Scanning" : "Disconnected"
        case .waitingForBike: "Waiting for the bike\(mode)"
        case .connecting: "Connecting\(name)\(mode)"
        case .discovering: "Discovering\(name)\(mode)"
        case .enablingNotifications: "Enabling notify\(name)\(mode)"
        case .connected: "Listening\(name)\(mode)"
        }
    }
}
