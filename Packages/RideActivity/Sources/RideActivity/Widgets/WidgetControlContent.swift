import Foundation

// The title and value line of each control, and whether the Sortie toggle is on.
public struct WidgetControlContent: Hashable, Sendable {
    public let title: String
    public let value: String?
    public let isOn: Bool

    init(title: String, value: String?, isOn: Bool = false) {
        self.title = title
        self.value = value
        self.isOn = isOn
    }

    public static func goHome(_ snapshot: WidgetSnapshot?, chosen id: UUID?) -> Self {
        snapshot?.destination(chosen: id) == nil
            ? Self(title: "Set Home", value: "In Places")
            : Self(title: "Go Home", value: nil)
    }

    public static func sortie(_ snapshot: WidgetSnapshot?) -> Self {
        switch snapshot?.recording {
        case .sortie: Self(title: "Recording", value: "Tap to end", isOn: true)
        case .ride: Self(title: "Sortie", value: "Ride on")
        case .idle, nil: Self(title: "Sortie", value: "Start")
        }
    }

    public static func parkedBike(_ snapshot: WidgetSnapshot?) -> Self {
        let value = if let snapshot, snapshot.recording != .idle {
            "Riding now"
        } else if snapshot?.parked == nil {
            "No spot yet"
        } else {
            "Directions"
        }
        return Self(title: "Parked bike", value: value)
    }

    public static let pinHere = Self(title: "Pin here", value: "To Places")
}
