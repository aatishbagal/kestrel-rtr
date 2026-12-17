import Foundation

// Opened by the ended Live Activity; the app routes it to the ride's detail screen.
public enum RideActivityLink {
    public static let scheme = "kestrel"
    static let rideHost = "ride"

    public static func ride(_ id: UUID) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = rideHost
        components.path = "/" + id.uuidString
        return components.url ?? URL(filePath: "/")
    }

    public static func rideID(from url: URL) -> UUID? {
        guard url.scheme == scheme, url.host() == rideHost else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }
}
