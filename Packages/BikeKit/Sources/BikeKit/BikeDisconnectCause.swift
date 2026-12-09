import Foundation

// Why a real-bike connection ended. Every reset of the connection carries one, and its note is what the
// traffic log, the Real bike section and the export's disconnectReason show.
public enum BikeDisconnectCause: Hashable, Sendable {
    case disconnectButton
    case writeTrialStop
    case sourceSwitched(to: BikeSource)
    case linkLost(BikeTransportError?)
    case bluetoothUnavailable(BikeRadioState)
    case setupFailed(String)
    case connectFailed(String)
    case pairingStarted
    case pairingCancelled
    case automaticConnectingTurnedOff
    case bikeForgotten

    public var endedByOwner: Bool {
        self == .disconnectButton || self == .writeTrialStop
    }

    // True when Kestrel itself cancels the link; false when the bike, iOS or the radio already ended it.
    var cancelsLink: Bool {
        switch self {
        case .disconnectButton, .writeTrialStop, .sourceSwitched, .setupFailed,
             .pairingStarted, .pairingCancelled, .automaticConnectingTurnedOff, .bikeForgotten: true
        case .linkLost, .bluetoothUnavailable, .connectFailed: false
        }
    }

    public var note: String {
        switch self {
        case .disconnectButton:
            "Disconnected by you: Disconnect button"
        case .writeTrialStop:
            "Disconnected by you: Stop"
        case .sourceSwitched(let source):
            "Disconnected: source switched to \(source.title)"
        case .linkLost(let error):
            Self.linkLostNote(error)
        case .bluetoothUnavailable(let state):
            "Disconnected by iOS: \(Self.describe(state))"
        case .setupFailed(let reason):
            "Disconnected by Kestrel: \(BLEBikeService.withoutFinalPeriod(reason))"
        case .connectFailed(let reason):
            "Disconnected by iOS: \(BLEBikeService.withoutFinalPeriod(reason))"
        case .pairingStarted:
            "Disconnected by you: pairing a bike"
        case .pairingCancelled:
            "Disconnected by you: pairing cancelled"
        case .automaticConnectingTurnedOff:
            "Disconnected by you: Connect automatically turned off"
        case .bikeForgotten:
            "Disconnected by you: bike forgotten"
        }
    }

    // The part after "who": for the failure banner, which already says the bike disconnected.
    public var detail: String {
        guard let separator = note.range(of: ": ") else { return note }
        return String(note[separator.upperBound...])
    }

    public static let connectionTimeoutCode = 6
    public static let peripheralDisconnectedCode = 7
    public static let peerRemovedPairingCode = 14

    // CBError codes, in CoreBluetooth's order, in plain words.
    public static func meaning(ofCBError code: Int) -> String {
        switch code {
        case 0: "unknown error"
        case 1: "invalid parameters"
        case 2: "invalid handle"
        case 3: "not connected"
        case 4: "out of space"
        case 5: "operation cancelled"
        case connectionTimeoutCode: "timed out (the bike went silent or ignition was turned off)"
        case peripheralDisconnectedCode: "the bike ended the connection"
        case 8: "UUID not allowed"
        case 9: "already advertising"
        case 10: "the connection failed"
        case 11: "connection limit reached"
        case 12: "unknown device"
        case 13: "operation not supported"
        case peerRemovedPairingCode: "the bike removed its pairing information"
        case 15: "encryption timed out"
        case 16: "too many paired devices"
        default: "unrecognised error"
        }
    }

    private static func linkLostNote(_ error: BikeTransportError?) -> String {
        guard let error else { return "Disconnected by the bike or iOS: no reason given" }
        let code = error.cbErrorCode ?? (error.isConnectionTimeout ? connectionTimeoutCode : nil)
        guard let code else { return "Disconnected by iOS: \(BLEBikeService.withoutFinalPeriod(error.message))" }
        let byBike = [connectionTimeoutCode, peripheralDisconnectedCode, peerRemovedPairingCode].contains(code)
        return "Disconnected by \(byBike ? "the bike" : "iOS"): CBError \(code), \(meaning(ofCBError: code))"
    }

    private static func describe(_ state: BikeRadioState) -> String {
        switch state {
        case .poweredOff: "Bluetooth turned off"
        case .unauthorized: "Bluetooth not allowed"
        case .resetting: "Bluetooth resetting"
        case .unsupported: "Bluetooth unavailable"
        case .unknown, .poweredOn: "Bluetooth state \(BLEBikeService.describe(state).lowercased())"
        }
    }
}
