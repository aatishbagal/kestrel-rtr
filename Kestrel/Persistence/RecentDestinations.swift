import Foundation
import NavKit

@Observable
final class RecentDestinations {
    static let defaultsKey = "navigation.recentDestinations"
    static let limit = 10
    static let sameDestinationMetres: Double = 50

    private(set) var destinations: [NavigationDestination]

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        destinations = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([NavigationDestination].self, from: $0) } ?? []
    }

    func add(_ destination: NavigationDestination) {
        let others = destinations.filter { $0.coordinate.distance(to: destination.coordinate) > Self.sameDestinationMetres }
        destinations = Array(([destination] + others).prefix(Self.limit))
        if let data = try? JSONEncoder().encode(destinations) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
