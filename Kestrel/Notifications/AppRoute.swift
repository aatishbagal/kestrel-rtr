import Foundation

// A place in the app that a notification can open. It travels in the notification's userInfo as plain strings.
// To add a destination, add a case, its kind and its two switch branches.
nonisolated enum AppRoute: Hashable, Sendable {
    case ride(UUID)

    private enum Kind: String {
        case ride
    }

    private static let kindKey = "route.kind"
    private static let idKey = "route.id"

    var userInfo: [String: String] {
        switch self {
        case .ride(let id): [Self.kindKey: Kind.ride.rawValue, Self.idKey: id.uuidString]
        }
    }

    // Nil for a kind this version does not know, which the app ignores.
    init?(userInfo: [AnyHashable: Any]) {
        guard let kind = (userInfo[Self.kindKey] as? String).flatMap(Kind.init(rawValue:)) else { return nil }
        switch kind {
        case .ride:
            guard let id = (userInfo[Self.idKey] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
            self = .ride(id)
        }
    }
}
