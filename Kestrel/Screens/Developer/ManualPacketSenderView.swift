import BikeKit
import BikeProtocol
import SwiftUI

// Rows for the Developer screen's list. "Sending" adds the packets to the log; a telemetry packet can
// also override the mock bike, so the rest of the app reacts to it.
struct ManualPacketSenderView: View {
    enum Kind: String, CaseIterable, Identifiable {
        case telemetry, navigation, text, phoneStatus, raw

        var id: Self { self }

        var title: String {
            switch self {
            case .telemetry: "Telemetry"
            case .navigation: "Navigation"
            case .text: "Text row"
            case .phoneStatus: "Phone status"
            case .raw: "Raw bytes"
            }
        }
    }

    let capture: PacketCapture

    @State private var kind = Kind.telemetry
    @State private var telemetry = TelemetryMessage(speedKmh: 62, rpm: 5_400, gear: 4)
    @State private var overridesBike = true
    @State private var navigation = NavigationMessage()
    @State private var text = "Pune Bypass"
    @State private var textDataID = DataID.textRows[0]
    @State private var phoneStatus = PhoneStatusMessage(date: .now)
    @State private var rawDataID = Packet.byteHex(DataID.phoneStatus)
    @State private var rawPayload = ""

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    var body: some View {
        SettingsGroup("Packet") {
            HStack {
                Text("Type")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Type", selection: $kind) {
                    ForEach(Kind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
            .sensoryFeedback(trigger: kind) { _, _ in
                isHapticsEnabled ? .selection : nil
            }
            fields
        }
        .kestrelListRow()

        SettingsGroup(packets.count > 1 ? "Preview · \(packets.count) packets" : "Preview") {
            VStack(alignment: .leading, spacing: 12) {
                if let error = validationError {
                    Text(error)
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                } else {
                    ForEach(Array(packets.enumerated()), id: \.offset) { _, packet in
                        VStack(alignment: .leading, spacing: 4) {
                            HexDump(bytes: packet.bytes)
                            Text("\(PacketCapture.describe(packet)) · checksum \(Packet.byteHex(packet.checksum))")
                                .font(.kestrelMeta)
                                .foregroundStyle(Color.boneSecondary)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .kestrelListRow()

        Button(sendTitle, action: send)
            .buttonStyle(.kestrelLight)
            .disabled(packets.isEmpty)
            .kestrelListRow(top: 12)
    }

    @ViewBuilder
    private var fields: some View {
        switch kind {
        case .telemetry:
            NumberField("Speed", value: byteBinding(\.speedKmh, on: $telemetry), range: 0...255, unit: "km/h")
            NumberField("RPM", value: wordBinding(\.rpm, on: $telemetry), range: 0...65_535)
            HStack {
                Text("Gear")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Gear", selection: $telemetry.gear) {
                    Text("N").tag(TelemetryMessage.neutral)
                    ForEach(UInt8(1)...5, id: \.self) { gear in
                        Text("\(gear)").tag(gear)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
            SettingsToggle("Override mock bike", isOn: $overridesBike)
        case .navigation:
            NumberField("Pictogram ID", value: byteBinding(\.pictogramID, on: $navigation), range: 0...255, showsHex: true)
            NumberField("Distance to turn", value: wordBinding(\.distanceToTurnMetres, on: $navigation), range: 0...65_535, unit: "m")
            NumberField("Remaining", value: Binding {
                Int(navigation.remainingDistanceMetres)
            } set: {
                navigation.remainingDistanceMetres = UInt32($0)
            }, range: 0...6_553_500, unit: "m")
            NumberField("Arrival hour", value: byteBinding(\.arrivalHour, on: $navigation), range: 0...23)
            NumberField("Arrival minute", value: byteBinding(\.arrivalMinute, on: $navigation), range: 0...59)
        case .text:
            HStack {
                Text("Data ID")
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                Picker("Data ID", selection: $textDataID) {
                    ForEach(DataID.textRows, id: \.self) { id in
                        Text(Packet.byteHex(id)).tag(id)
                    }
                }
                .labelsHidden()
            }
            .settingsRowHeight()
            TextField("Text", text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .settingsRowHeight()
            Text("\(text.count) of \(TextRowMessage.characterLimit) characters · \(text.utf8.count) UTF-8 bytes")
                .font(.kestrelMeta)
                .foregroundStyle(Color.boneSecondary)
                .padding(.bottom, 8)
        case .phoneStatus:
            NumberField("Network byte", value: byteBinding(\.networkType, on: $phoneStatus), range: 0...255, showsHex: true)
            NumberField("Signal bars", value: byteBinding(\.signalBars, on: $phoneStatus), range: 0...255)
            NumberField("Battery bars", value: byteBinding(\.batteryBars, on: $phoneStatus), range: 0...255)
            NumberField("Temperature", value: Binding {
                Int(phoneStatus.temperatureCelsius)
            } set: {
                phoneStatus.temperatureCelsius = Int8($0)
            }, range: -128...127, unit: "°C")
            SettingsRow("Time and date") {
                Text("When sent")
            }
        case .raw:
            HStack {
                Text("Data ID")
                Spacer(minLength: 8)
                TextField("4A", text: $rawDataID)
                    .font(.kestrelLabel.monospaced())
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
            }
            .settingsRowHeight()
            TextField("Payload, up to 16 hex bytes", text: $rawPayload, axis: .vertical)
                .font(.kestrelLabel.monospaced())
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
                .settingsRowHeight()
            Text("Start, end and checksum bytes are added for you.")
                .font(.kestrelMeta)
                .foregroundStyle(Color.boneSecondary)
                .padding(.bottom, 8)
        }
    }

    private var sendTitle: String {
        kind == .telemetry && overridesBike ? "Send and override" : "Send"
    }

    private var validationError: String? {
        guard kind == .raw else { return nil }
        guard let bytes = try? Packet.bytes(fromHex: rawDataID), bytes.count == 1 else {
            return "The data ID must be one hex byte, such as 4A."
        }
        guard let payload = try? Packet.bytes(fromHex: rawPayload), payload.count <= Packet.payloadLength else {
            return "The payload must be up to 16 hex bytes, such as 04 1E 00."
        }
        return nil
    }

    private var packets: [Packet] {
        switch kind {
        case .telemetry:
            return [telemetry.packet]
        case .navigation:
            return [navigation.packet]
        case .text:
            return TextRowMessage(text: text, dataID: textDataID).packets
        case .phoneStatus:
            return [stampedPhoneStatus(at: .now).packet]
        case .raw:
            guard validationError == nil,
                  let dataID = try? Packet.bytes(fromHex: rawDataID).first,
                  let payload = try? Packet.bytes(fromHex: rawPayload),
                  let packet = Packet(dataID: dataID, payload: payload)
            else { return [] }
            return [packet]
        }
    }

    private func stampedPhoneStatus(at date: Date) -> PhoneStatusMessage {
        var message = PhoneStatusMessage(date: date)
        message.networkType = phoneStatus.networkType
        message.signalBars = phoneStatus.signalBars
        message.batteryBars = phoneStatus.batteryBars
        message.temperatureCelsius = phoneStatus.temperatureCelsius
        return message
    }

    private func send() {
        let packets = packets
        guard let first = packets.first else { return }
        let note = kind == .text ? "Manual: text \(Packet.byteHex(textDataID)), \"\(text)\"" : "Manual: \(PacketCapture.describe(first))"
        capture.send(packets, note: note)
        if kind == .telemetry, overridesBike {
            capture.overrideBike(with: telemetry)
        }
    }

    private func byteBinding<Message>(_ keyPath: WritableKeyPath<Message, UInt8>, on message: Binding<Message>) -> Binding<Int> {
        Binding {
            Int(message.wrappedValue[keyPath: keyPath])
        } set: {
            message.wrappedValue[keyPath: keyPath] = UInt8($0)
        }
    }

    private func wordBinding<Message>(_ keyPath: WritableKeyPath<Message, UInt16>, on message: Binding<Message>) -> Binding<Int> {
        Binding {
            Int(message.wrappedValue[keyPath: keyPath])
        } set: {
            message.wrappedValue[keyPath: keyPath] = UInt16($0)
        }
    }
}

// A number pad field that keeps its value inside `range` as the developer types.
private struct NumberField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit: String?
    var showsHex = false

    @State private var text = ""

    init(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, unit: String? = nil, showsHex: Bool = false) {
        self.title = title
        _value = value
        self.range = range
        self.unit = unit
        self.showsHex = showsHex
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 8)
            TextField(title, text: $text, prompt: Text("\(range.lowerBound)"))
                .keyboardType(range.lowerBound < 0 ? .numbersAndPunctuation : .numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 120)
            if let unit {
                Text(unit)
                    .foregroundStyle(Color.boneSecondary)
            }
            if showsHex {
                Text(Packet.byteHex(UInt8(clamping: value)))
                    .font(.kestrelMeta.monospaced())
                    .foregroundStyle(Color.boneSecondary)
            }
        }
        .settingsRowHeight()
        .onAppear {
            text = "\(value)"
        }
        .onChange(of: text) {
            guard let number = Int(text) else { return }
            value = min(max(number, range.lowerBound), range.upperBound)
        }
        .onChange(of: value) {
            if Int(text) != value {
                text = "\(value)"
            }
        }
    }
}

#Preview {
    let bikeService = MockBikeService()
    List {
        ManualPacketSenderView(capture: PacketCapture(bikeService: bikeService))
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
