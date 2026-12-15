import AppIntents
import RideActivity

// Compiled into both the app and the extension. The system runs a LiveActivityIntent in the
// app's process, where RideActivityRegistry reaches the running services; anywhere else
// nothing is registered and the intent does nothing.
enum RideEndStep: String, AppEnum {
    case request
    case save
    case discard
    case cancel
    // From a widget, where there is no confirmation to show: ends the ride at once.
    case finish

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ride end step"
    static let caseDisplayRepresentations: [RideEndStep: DisplayRepresentation] = [
        .request: "End ride",
        .save: "Save ride",
        .discard: "Discard ride",
        .cancel: "Keep riding",
        .finish: "End ride now"
    ]

    // Nil for the step that the Live Activity does not take part in.
    var action: RideActivityAction? {
        switch self {
        case .request: .requestEndRide
        case .save: .endRide
        case .discard: .discardRide
        case .cancel: .cancelEnd
        case .finish: nil
        }
    }
}

enum NavigationEndStep: String, AppEnum {
    case request
    case end
    case cancel

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Navigation end step"
    static let caseDisplayRepresentations: [NavigationEndStep: DisplayRepresentation] = [
        .request: "End navigation",
        .end: "Confirm end navigation",
        .cancel: "Keep navigating"
    ]

    var action: RideActivityAction {
        switch self {
        case .request: .requestEndNavigation
        case .end: .endNavigation
        case .cancel: .cancelEnd
        }
    }
}

struct EndRideIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End ride"
    static let openAppWhenRun = false
    static let isDiscoverable = false

    @Parameter(title: "Step")
    var step: RideEndStep

    init() {}

    init(_ step: RideEndStep) {
        self.step = step
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let action = step.action {
            RideActivityRegistry.shared.perform(action)
        } else {
            try WidgetActionRegistry.shared.requireHandler().endRide()
        }
        return .result()
    }
}

struct EndNavigationIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End navigation"
    static let openAppWhenRun = false
    static let isDiscoverable = false

    @Parameter(title: "Step")
    var step: NavigationEndStep

    init() {}

    init(_ step: NavigationEndStep) {
        self.step = step
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        RideActivityRegistry.shared.perform(step.action)
        return .result()
    }
}

// The widgets' and controls' intents. Those that act without opening Kestrel are LiveActivityIntents too, which makes
// the system run them in the app's process. None of them talks to the bike.
struct StartSortieIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start sortie"
    static let description = IntentDescription("Starts recording a sortie. A ride that Kestrel is already recording becomes the sortie.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

    static var parameterSummary: some ParameterSummary {
        Summary("Start a sortie")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        do {
            try WidgetActionRegistry.shared.requireHandler().startSortie()
        } catch WidgetActionError.locationDenied {
            try await continueInForeground(alwaysConfirm: false)
            try WidgetActionRegistry.shared.requireHandler().showLocationProblem()
        }
        return .result()
    }
}

struct SetSortieRecordingIntent: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Set sortie recording"
    static let description = IntentDescription("Starts or ends recording a sortie.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    static let isDiscoverable = false

    @Parameter(title: "Recording")
    var value: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set sortie recording to \(\.$value)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        do {
            try WidgetActionRegistry.shared.setSortieRecording(value)
        } catch WidgetActionError.locationDenied {
            try await continueInForeground(alwaysConfirm: false)
            try WidgetActionRegistry.shared.requireHandler().showLocationProblem()
        }
        return .result()
    }
}

struct WalkToParkedBikeIntent: AppIntent {
    static let title: LocalizedStringResource = "Walk to parked bike"
    static let description = IntentDescription("Opens walking directions to your parked bike in Apple Maps.")
    static let openAppWhenRun = true

    static var parameterSummary: some ParameterSummary {
        Summary("Get walking directions to the parked bike")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try WidgetActionRegistry.shared.requireHandler().openWalkingDirections()
        return .result()
    }
}

struct PlaceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Pinned place"
    static let defaultQuery = PlaceQuery()

    let id: UUID
    let name: String

    init(_ place: WidgetSnapshot.PinnedPlace) {
        id = place.id
        name = place.name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

// Reads the snapshot, so a control can offer the pinned places without starting the app.
struct PlaceQuery: EntityQuery {
    var store = WidgetSnapshotStore.shared

    func entities(for identifiers: [UUID]) async throws -> [PlaceEntity] {
        (store.load()?.pinnedPlaces(for: identifiers) ?? []).map(PlaceEntity.init)
    }

    func suggestedEntities() async throws -> [PlaceEntity] {
        (store.load()?.pinned ?? []).map(PlaceEntity.init)
    }
}

struct StartNavigationIntent: AppIntent {
    static let title: LocalizedStringResource = "Navigate to a pinned place"
    static let description = IntentDescription("Opens Kestrel with the route to a pinned place.")
    static let openAppWhenRun = true

    // Without a place, Kestrel opens its places so that one can be pinned.
    @Parameter(title: "Place")
    var place: PlaceEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Navigate to \(\.$place)")
    }

    init() {}

    init(place: PlaceEntity?) {
        self.place = place
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try WidgetActionRegistry.shared.requireHandler().openNavigation(to: place?.id)
        return .result()
    }
}

struct PinCurrentLocationIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pin current location"
    static let description = IntentDescription("Saves where you are to your pinned places in Kestrel.")
    static let openAppWhenRun = false

    static var parameterSummary: some ParameterSummary {
        Summary("Pin the current location")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let name = try await WidgetActionRegistry.shared.requireHandler().pinCurrentLocation()
        return .result(dialog: "Pinned: \(name)")
    }
}
