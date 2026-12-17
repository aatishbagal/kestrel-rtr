import Foundation

// A place in the app that a notification can open. It travels in the notification's userInfo as plain strings.
// To add a destination, add a case, its kind and its two switch branches.
nonisolated enum AppRoute: Hashable, Sendable {
    case ride(UUID)
    // The two that live in the Garage tab: a document, and the service log.
    case document(UUID)
    case service

    private enum Kind: String {
        case ride
        case document
        case service
    }

    private static let kindKey = "route.kind"
    private static let idKey = "route.id"

    var userInfo: [String: String] {
        switch self {
        case .ride(let id): [Self.kindKey: Kind.ride.rawValue, Self.idKey: id.uuidString]
        case .document(let id): [Self.kindKey: Kind.document.rawValue, Self.idKey: id.uuidString]
        case .service: [Self.kindKey: Kind.service.rawValue]
        }
    }

    // Nil for a kind this version does not know, which the app ignores.
    init?(userInfo: [AnyHashable: Any]) {
        guard let kind = (userInfo[Self.kindKey] as? String).flatMap(Kind.init(rawValue:)) else { return nil }
        let id = (userInfo[Self.idKey] as? String).flatMap(UUID.init(uuidString:))
        switch kind {
        case .ride:
            guard let id else { return nil }
            self = .ride(id)
        case .document:
            guard let id else { return nil }
            self = .document(id)
        case .service:
            self = .service
        }
    }

    // Garage reminders are shown once, so one that comes due over the open app is kept in Notification Center.
    var staysInNotificationCenter: Bool {
        switch self {
        case .ride: false
        case .document, .service: true
        }
    }
}
