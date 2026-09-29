import Foundation

struct LifetimeStats: Equatable {
    var rideCount = 0
    var distance: Double = 0
    var topSpeed: Double?
    var timeRidden: TimeInterval = 0

    init(rides: [Ride]) {
        rideCount = rides.count
        distance = rides.reduce(0) { $0 + $1.distance }
        topSpeed = rides.map(\.topSpeed).max()
        timeRidden = rides.reduce(0) { $0 + $1.duration }
    }
}
