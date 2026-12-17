import BikeKit
import Foundation

// The plain-text status Home and Settings show for the connection manager's state. Demo data, which only
// Developer mode offers, keeps the wording Home has always used for the mock. Raw causes and error codes
// are shown only in Developer mode, after a plain sentence.
nonisolated enum BikeConnectionText {
    struct Home: Equatable {
        let title: String
        let detail: String
        let isActive: Bool
    }

    struct Settings: Equatable {
        let status: String
        let note: String?
        let isActive: Bool
    }

    static func home(
        _ state: BikeConnectionManagerState?,
        status: BikeStatus,
        lastKnown: LastKnownBike?,
        isStalled: Bool,
        showsPairingPrompt: Bool = false,
        now: Date
    ) -> Home {
        let seen = seenText(lastKnown, now: now)
        if showsPairingPrompt, state?.isConnecting == true {
            return Home(title: BikeConnectionManager.pairingPromptText, detail: seen, isActive: false)
        }
        switch state {
        case nil, .demoData:
            let isLive = status.connection == .connected
            let detail = isLive ? (status.telemetry == nil ? "Waiting for data" : "Live") : seen
            return Home(title: connectionText(status.connection), detail: detail, isActive: isLive)
        case .unpaired:
            return Home(title: "No bike paired yet", detail: "Pair your bike in Settings", isActive: false)
        case .automaticOff:
            return Home(title: "Disconnected", detail: "Connect automatically is off", isActive: false)
        case .bluetoothOff:
            return Home(title: "Bluetooth is off", detail: seen, isActive: false)
        case .bluetoothUnauthorized:
            return Home(title: "Bluetooth not allowed", detail: "Allow Bluetooth in Settings", isActive: false)
        case .bluetoothUnavailable:
            return Home(title: "Bluetooth unavailable", detail: seen, isActive: false)
        case .waitingForBike:
            return Home(title: "Waiting for the bike", detail: seen, isActive: false)
        case .linking, .discovering, .enablingNotify:
            return Home(title: "Connecting", detail: seen, isActive: false)
        case .startingStream:
            return Home(title: "Connected", detail: "Waiting for data", isActive: true)
        case .connectedNoData:
            return Home(title: "Connected", detail: "No data from the bike", isActive: true)
        case .live:
            return Home(title: "Connected", detail: isStalled ? "No data for a moment" : "Live", isActive: true)
        case .bikeOff(let since, _, let isIgnitionOff):
            let ago = agoText(since, now: now)
            return Home(title: isIgnitionOff ? "Bike is off" : "Disconnected", detail: ago.map { "\($0) ago" } ?? "Just now", isActive: false)
        case .failed:
            return Home(title: "Connection stopped", detail: "Retry in Settings", isActive: false)
        case .pausedByOwner:
            return Home(title: "Paused", detail: "Reconnect in Settings", isActive: false)
        }
    }

    // Developer mode only. Why Kestrel is still on demo data after the owner chose the real bike: in
    // Developer mode the connection manager switches back on its own when iOS reports no Bluetooth it can
    // use (the Simulator always does). Without this note the switch just snaps back.
    static func demoFallbackNote(source: BikeSource, radio: BikeRadioState?) -> String? {
        guard source == .mock, radio == .unsupported else { return nil }
        return "This device has no Bluetooth Kestrel can use, such as the Simulator, so Kestrel stays on demo data."
    }

    static func settings(
        _ state: BikeConnectionManagerState?,
        isStalled: Bool,
        showsPairingPrompt: Bool = false,
        showsDetails: Bool = false
    ) -> Settings {
        if showsPairingPrompt, state?.isConnecting == true {
            return Settings(status: "Connecting", note: BikeConnectionManager.pairingPromptText, isActive: false)
        }
        switch state {
        case nil, .demoData:
            return Settings(status: "Demo data", note: nil, isActive: false)
        case .unpaired:
            return Settings(status: "Not paired", note: "No bike paired yet. Use Pair bike to have Kestrel connect to it.", isActive: false)
        case .automaticOff:
            return Settings(status: "Not connecting", note: "Connect automatically is off. Turn it on to have Kestrel connect to the bike.", isActive: false)
        case .bluetoothOff:
            return Settings(status: "Bluetooth is off", note: "Turn Bluetooth on in Control Center. Kestrel connects again on its own.", isActive: false)
        case .bluetoothUnauthorized:
            return Settings(status: "Not allowed", note: "Allow Bluetooth for Kestrel in the Settings app.", isActive: false)
        case .bluetoothUnavailable:
            return Settings(status: "Unavailable", note: "This device has no Bluetooth Kestrel can use.", isActive: false)
        case .waitingForBike:
            return Settings(status: "Waiting", note: "Kestrel connects when you switch the ignition on near this phone.", isActive: false)
        case .linking, .discovering, .enablingNotify:
            return Settings(status: "Connecting", note: nil, isActive: false)
        case .startingStream:
            return Settings(status: "Connected", note: "Sending the opening sequence.", isActive: true)
        case .connectedNoData:
            return Settings(status: "Connected", note: "No data arrived after the opening sequence. Kestrel did not send it again.", isActive: true)
        case .live:
            return Settings(status: "Live", note: isStalled ? "No data for a few seconds. Nothing was resent." : nil, isActive: true)
        case .bikeOff(let since, let cause, let isIgnitionOff):
            let time = since.formatted(date: .omitted, time: .shortened)
            let note = isIgnitionOff
                ? "Switched off at \(time). Kestrel connects again when you switch the ignition on."
                : "Disconnected at \(time). Kestrel connects again when the bike is back." + details(cause, shown: showsDetails)
            return Settings(status: isIgnitionOff ? "Bike off" : "Disconnected", note: note, isActive: false)
        case .failed(let reason, let step):
            let note = "Kestrel could not finish connecting to the bike and does not try again until you press Retry."
                + details("\(step.title): \(sentence(reason))", shown: showsDetails)
            return Settings(status: "Stopped", note: note, isActive: false)
        case .pausedByOwner:
            return Settings(status: "Paused", note: "You disconnected the bike. Kestrel does not connect on its own until you press Reconnect.", isActive: false)
        }
    }

    static func connectionText(_ connection: BikeConnectionState) -> String {
        switch connection {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        }
    }

    static func seenText(_ lastKnown: LastKnownBike?, now: Date) -> String {
        guard let lastKnown, lastKnown.hasValues else { return "No bike data yet" }
        return agoText(lastKnown.seenAt, now: now).map { "Seen \($0) ago" } ?? "Seen just now"
    }

    // Nil under a minute.
    static func agoText(_ date: Date, now: Date, width: Duration.UnitsFormatStyle.UnitWidth = .abbreviated) -> String? {
        let age = max(now.timeIntervalSince(date), 0)
        guard age >= 60 else { return nil }
        return Duration.seconds(age).formatted(.units(allowed: [.days, .hours, .minutes], width: width, maximumUnitCount: 1))
    }

    private static func details(_ text: String, shown: Bool) -> String {
        shown ? " Details: \(BLEBikeService.withoutFinalPeriod(text))." : ""
    }

    private static func sentence(_ text: String) -> String {
        BLEBikeService.withoutFinalPeriod(text) + "."
    }
}
