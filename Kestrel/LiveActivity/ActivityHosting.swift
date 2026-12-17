import ActivityKit
import Foundation
import OSLog
import RideActivity

struct HostedActivity: Equatable {
    let id: String
    let attributes: RideActivityAttributes
    let state: RideActivityState?
}

enum ActivityDismissal: Equatable {
    case immediate
    case after(Date)
}

enum ActivityStartError: Error, Equatable {
    case disabled
    case appInBackground
    case failed(String)
}

// Keeps ActivityKit out of LiveActivityController so it can be tested with a fake.
@MainActor
protocol ActivityHosting: AnyObject {
    var areActivitiesEnabled: Bool { get }
    func activities() -> [HostedActivity]
    func start(_ attributes: RideActivityAttributes, state: RideActivityState) throws(ActivityStartError) -> String
    func update(_ id: String, state: RideActivityState)
    func end(_ id: String, state: RideActivityState?, dismissal: ActivityDismissal)
}

@MainActor
final class SystemActivityHost: ActivityHosting {
    private var pending: Task<Void, Never>?
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "LiveActivity")

    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func activities() -> [HostedActivity] {
        Activity<RideActivityAttributes>.activities.map {
            HostedActivity(id: $0.id, attributes: $0.attributes, state: $0.content.state)
        }
    }

    func start(_ attributes: RideActivityAttributes, state: RideActivityState) throws(ActivityStartError) -> String {
        do {
            return try Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: nil), pushType: nil).id
        } catch let error as ActivityAuthorizationError {
            logger.error("Could not start the Live Activity: \(error.localizedDescription)")
            switch error {
            case .denied: throw .disabled
            case .visibility: throw .appInBackground
            default: throw .failed(error.localizedDescription)
            }
        } catch {
            logger.error("Could not start the Live Activity: \(error.localizedDescription)")
            throw .failed(error.localizedDescription)
        }
    }

    func update(_ id: String, state: RideActivityState) {
        enqueue {
            await Self.activity(id)?.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    func end(_ id: String, state: RideActivityState?, dismissal: ActivityDismissal) {
        let policy: ActivityUIDismissalPolicy = switch dismissal {
        case .immediate: .immediate
        case .after(let date): .after(date)
        }
        enqueue {
            await Self.activity(id)?.end(state.map { ActivityContent(state: $0, staleDate: nil) }, dismissalPolicy: policy)
        }
    }

    // ActivityKit's calls are async; chaining them keeps updates in the order they were made.
    private func enqueue(_ operation: @escaping @Sendable () async -> Void) {
        let previous = pending
        pending = Task {
            await previous?.value
            await operation()
        }
    }

    nonisolated private static func activity(_ id: String) -> Activity<RideActivityAttributes>? {
        Activity<RideActivityAttributes>.activities.first { $0.id == id }
    }
}
