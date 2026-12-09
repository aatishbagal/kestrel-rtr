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

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ride end step"
    static let caseDisplayRepresentations: [RideEndStep: DisplayRepresentation] = [
        .request: "End ride",
        .save: "Save ride",
        .discard: "Discard ride",
        .cancel: "Keep riding"
    ]

    var action: RideActivityAction {
        switch self {
        case .request: .requestEndRide
        case .save: .endRide
        case .discard: .discardRide
        case .cancel: .cancelEnd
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
        RideActivityRegistry.shared.perform(step.action)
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
