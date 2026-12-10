import Foundation
import WatchConnectivity
import WatchLink

// The Watch end of WatchConnectivity: receives the phone's state and cues, and sends commands back.
@MainActor
final class PhoneLink: NSObject {
    nonisolated static let replyKey = "ok"

    var onMessage: ((WatchMessage) -> Void)?

    private let session: WCSession? = WCSession.isSupported() ? .default : nil

    func activate() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    // A quiet no-op when the phone cannot be reached: nothing is queued.
    func send(_ message: WatchMessage) {
        guard let session, session.activationState == .activated, session.isReachable,
              let dictionary = try? message.dictionary() else { return }
        session.sendMessage(dictionary, replyHandler: nil, errorHandler: nil)
    }

    private func received(_ message: WatchMessage) {
        onMessage?(message)
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        guard activationState == .activated, let message = WatchMessage(dictionary: session.receivedApplicationContext) else { return }
        Task { @MainActor in self.received(message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let message = WatchMessage(dictionary: applicationContext) else { return }
        Task { @MainActor in self.received(message) }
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
