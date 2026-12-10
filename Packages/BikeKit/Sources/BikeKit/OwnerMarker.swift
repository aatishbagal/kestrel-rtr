import Foundation

// A fixed label the owner taps to note what they did or saw, so it lines up with the bytes in the log and
// export. Markers are never sent to the bike and change no behaviour.
public enum OwnerMarker: String, CaseIterable, Hashable, Sendable, Identifiable, Codable {
    case engineStarted
    case engineStopped
    case sideStandUp
    case sideStandDown
    case ignitionOn
    case ignitionOff
    case modeUrban
    case modeSport
    case modeRain
    case modeOther
    case lightOn
    case lightOff
    case clockChecked
    case dashBarsChanged

    public var id: Self { self }

    public var title: String {
        switch self {
        case .engineStarted: "Engine started"
        case .engineStopped: "Engine stopped"
        case .sideStandUp: "Side stand up"
        case .sideStandDown: "Side stand down"
        case .ignitionOn: "Ignition on"
        case .ignitionOff: "Ignition off"
        case .modeUrban: "Mode Urban"
        case .modeSport: "Mode Sport"
        case .modeRain: "Mode Rain"
        case .modeOther: "Mode other"
        case .lightOn: "Light on"
        case .lightOff: "Light off"
        case .clockChecked: "Clock checked"
        case .dashBarsChanged: "Dash bars changed"
        }
    }
}

public struct OwnerMarkerEntry: Hashable, Sendable, Identifiable {
    public let id: Int
    public let marker: OwnerMarker
    public let date: Date
}

extension BLEBikeService {
    nonisolated public static let markerLimit = 500

    // Logs the marker with its time. Nothing reaches the transport.
    public func mark(_ marker: OwnerMarker) {
        let date = clock.now()
        markers.append(OwnerMarkerEntry(id: nextMarkerID, marker: marker, date: date))
        nextMarkerID += 1
        if markers.count > Self.markerLimit {
            markers.removeFirst(markers.count - Self.markerLimit)
        }
        log(.event, "Owner marker: \(marker.title)", date: date, marker: marker)
    }
}
