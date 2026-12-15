import Foundation

// Every widget and control that reads the snapshot, with the kind WidgetKit knows it by.
public enum WidgetSurface: String, CaseIterable, Sendable {
    case home = "KestrelHomeWidget"
    case lockParked = "KestrelParkedWidget"
    case lockSortie = "KestrelSortieWidget"
    case lockDirections = "KestrelDirectionsWidget"
    case lockInline = "KestrelInlineWidget"
    case goHomeControl = "KestrelGoHomeControl"
    case sortieControl = "KestrelSortieControl"
    case parkedBikeControl = "KestrelParkedBikeControl"
    case pinHereControl = "KestrelPinHereControl"

    public var kind: String {
        rawValue
    }

    public var isControl: Bool {
        switch self {
        case .home, .lockParked, .lockSortie, .lockDirections, .lockInline: false
        case .goHomeControl, .sortieControl, .parkedBikeControl, .pinHereControl: true
        }
    }

    // The ones whose content differs between two snapshots.
    public static func affected(from old: WidgetSnapshot?, to new: WidgetSnapshot) -> [WidgetSurface] {
        guard let old else { return allCases.filter { $0 != .pinHereControl } }
        let parked = old.parked != new.parked
        let fuel = old.fuelBars != new.fuelBars
        let recording = old.recording != new.recording
        let bikeSeen = old.hasBikeData != new.hasBikeData
        return allCases.filter { surface in
            switch surface {
            case .home: parked || fuel || recording || bikeSeen || old.odometerKm != new.odometerKm || old.week != new.week || old.theme != new.theme
            case .lockParked, .lockInline: parked || fuel || recording || bikeSeen
            case .lockSortie: fuel || recording
            case .lockDirections, .parkedBikeControl: parked || recording
            case .goHomeControl: old.pinned != new.pinned
            case .sortieControl: recording
            case .pinHereControl: false
            }
        }
    }
}
