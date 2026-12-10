import Foundation
import OSLog
import WatchConnectivity
import WatchLink

enum WatchDelivery: Equatable {
    case delivered
    case handedToSystem
    case notReachable
    case notInstalled
    case timedOut
    case failed(String)

    var title: String {
        switch self {
        case .delivered: "Delivered"
        case .handedToSystem: "Queued as latest state"
        case .notReachable: "Dropped, Watch not reachable"
        case .notInstalled: "Not sent, Kestrel is not installed on the Watch"
        case .timedOut: "No answer in time"
        case .failed(let reason): "Failed: \(reason)"
        }
    }
}

struct WatchLinkStatus: Equatable {
    var isSupported: Bool
    var isPaired: Bool
    var isAppInstalled: Bool
    var isReachable: Bool

    static let unknown = WatchLinkStatus(isSupported: true, isPaired: false, isAppInstalled: false, isReachable: false)
    static let unsupported = WatchLinkStatus(isSupported: false, isPaired: false, isAppInstalled: false, isReachable: false)

    var pairedText: String {
        guard isSupported else { return "Not supported" }
        return isPaired ? "Paired" : "Not paired"
    }

    var installedText: String {
        isPaired && isAppInstalled ? "Installed" : "Not installed"
    }

    var reachableText: String {
        isPaired && isAppInstalled && isReachable ? "Reachable" : "Not reachable"
    }
}

// Keeps WatchConnectivity out of WatchSyncService so it can be tested with a fake.
@MainActor
protocol WatchSessionHosting: AnyObject {
    var status: WatchLinkStatus { get }
    var onStatusChange: ((WatchLinkStatus) -> Void)? { get set }
    var onMessage: ((WatchMessage) -> Void)? { get set }
    func activate()
    // The latest state, kept by the system and handed to the Watch app when it next runs.
    func updateContext(_ message: WatchMessage) -> WatchDelivery
    // Delivered now or not at all: never queued.
    func send(_ message: WatchMessage, timeout: TimeInterval, completion: @escaping (WatchDelivery) -> Void)
}

@MainActor
final class SystemWatchSession: NSObject, WatchSessionHosting {
    nonisolated static let replyKey = "ok"

    private(set) var status = WatchLinkStatus.unknown
    var onStatusChange: ((WatchLinkStatus) -> Void)?
    var onMessage: ((WatchMessage) -> Void)?

    private let session: WCSession? = WCSession.isSupported() ? .default : nil
    private var pending: [UUID: (WatchDelivery) -> Void] = [:]
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "WatchLink")

    func activate() {
        guard let session else {
            setStatus(.unsupported)
            return
        }
        session.delegate = self
        session.activate()
    }

    func updateContext(_ message: WatchMessage) -> WatchDelivery {
        guard let session, session.activationState == .activated, session.isPaired else { return .notReachable }
        guard session.isWatchAppInstalled else { return .notInstalled }
        do {
            try session.updateApplicationContext(message.dictionary())
            return .handedToSystem
        } catch {
            logger.error("Could not update the Watch context: \(error.localizedDescription)")
            return .failed(error.localizedDescription)
        }
    }

    func send(_ message: WatchMessage, timeout: TimeInterval, completion: @escaping (WatchDelivery) -> Void) {
        guard let session, session.activationState == .activated, session.isReachable else {
            completion(.notReachable)
            return
        }
        let dictionary: [String: Any]
        do {
            dictionary = try message.dictionary()
        } catch {
            completion(.failed(error.localizedDescription))
            return
        }
        let id = UUID()
        pending[id] = completion
        // WatchConnectivity calls these on its own queue, so they must not inherit the main actor.
        session.sendMessage(dictionary) { @Sendable [weak self] _ in
            Task { @MainActor in self?.finish(id, with: .delivered) }
        } errorHandler: { @Sendable [weak self] error in
            let reason = error.localizedDescription
            Task { @MainActor in self?.finish(id, with: .failed(reason)) }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeout))
            self?.finish(id, with: .timedOut)
        }
    }

    private func finish(_ id: UUID, with result: WatchDelivery) {
        pending.removeValue(forKey: id)?(result)
    }

    private func refreshStatus() {
        guard let session else { return }
        let isActivated = session.activationState == .activated
        setStatus(WatchLinkStatus(
            isSupported: true,
            isPaired: isActivated && session.isPaired,
            isAppInstalled: isActivated && session.isWatchAppInstalled,
            isReachable: isActivated && session.isReachable
        ))
    }

    private func setStatus(_ status: WatchLinkStatus) {
        guard status != self.status else { return }
        self.status = status
        onStatusChange?(status)
    }

    private func received(_ message: WatchMessage) {
        onMessage?(message)
    }
}

extension SystemWatchSession: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in self.refreshStatus() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in self.refreshStatus() }
    }

    // Called when the rider switches to another Watch: activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshStatus() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refreshStatus() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let decoded = WatchMessage(dictionary: message) else { return }
        Task { @MainActor in self.received(decoded) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        replyHandler([Self.replyKey: true])
        guard let decoded = WatchMessage(dictionary: message) else { return }
        Task { @MainActor in self.received(decoded) }
    }
}
