import Foundation
import LocalAuthentication
import Observation

nonisolated enum OwnerAuthentication: Hashable, Sendable {
    case confirmed
    case refused
    // The device has no passcode, so iOS has nothing to check against.
    case unavailable
}

// Keeps LocalAuthentication out of the lock so it can be tested with a fake.
protocol OwnerAuthenticating {
    func authenticate(reason: String) async -> OwnerAuthentication
}

struct DeviceOwnerAuthenticator: OwnerAuthenticating {
    func authenticate(reason: String) async -> OwnerAuthentication {
        // A new context each time, so an earlier unlock is never reused.
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return error?.code == LAError.passcodeNotSet.rawValue ? .unavailable : .refused
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) ? .confirmed : .refused
        } catch {
            return .refused
        }
    }
}

// Hides scans until the owner proves who they are. Each document screen has its own lock, and it closes again when
// Kestrel leaves the screen.
@Observable
final class DocumentScanLock {
    static let unavailableMessage = "This iPhone has no passcode. Set one in iOS Settings to see scans, or turn off Lock document scans in Kestrel's Settings."

    private(set) var isUnlocked = false
    private(set) var message: String?

    @ObservationIgnored private let authenticator: any OwnerAuthenticating
    @ObservationIgnored private let defaults: UserDefaults

    init(authenticator: any OwnerAuthenticating = DeviceOwnerAuthenticator(), defaults: UserDefaults = .standard) {
        self.authenticator = authenticator
        self.defaults = defaults
    }

    var isSwitchedOn: Bool {
        defaults.object(forKey: SettingsKeys.locksDocumentScans) as? Bool ?? true
    }

    var showsScans: Bool {
        isUnlocked || !isSwitchedOn
    }

    func unlock() async {
        guard !showsScans else { return }
        switch await authenticator.authenticate(reason: "Show the scans of this document") {
        case .confirmed:
            isUnlocked = true
            message = nil
        case .refused:
            message = nil
        case .unavailable:
            message = Self.unavailableMessage
        }
    }

    func lock() {
        isUnlocked = false
    }

    // Turning the lock off shows every scan, so it needs the same proof. Turning it on does not.
    func setSwitchedOn(_ isOn: Bool) async {
        if !isOn, await authenticator.authenticate(reason: "Turn off Lock document scans") == .refused { return }
        defaults.set(isOn, forKey: SettingsKeys.locksDocumentScans)
    }
}
