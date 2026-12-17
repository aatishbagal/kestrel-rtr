import Foundation
import NavKit

// Where the demo bike is: it moves along the demo route at the simulated bike's speed. Never uses Core Location,
// so iOS is not asked for permission and the phone's own position is not read.
final class DemoLocationProvider: LocationProvider {
    static let interval = Duration.seconds(1)
    private static let accuracyMetres = 5.0

    private let speedKmh: () -> Double
    private var distance = 0.0
    private var updates: Task<Void, Never>?
    private var continuations: [UUID: AsyncStream<LocationFix>.Continuation] = [:]

    init(speedKmh: @escaping () -> Double) {
        self.speedKmh = speedKmh
    }

    func requestAuthorization() {}

    func setUpdating(_ isUpdating: Bool) {
        guard isUpdating else {
            updates?.cancel()
            updates = nil
            return
        }
        guard updates == nil else { return }
        updates = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval)
                guard !Task.isCancelled else { return }
                self?.advance(by: Self.interval / .seconds(1), at: .now)
            }
        }
    }

    func locationUpdates() -> AsyncStream<LocationFix> {
        let (stream, continuation) = AsyncStream.makeStream(of: LocationFix.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.continuations[id] = nil
            }
        }
        return stream
    }

    func currentLocation() async -> LocationFix? {
        fix(at: .now)
    }

    func advance(by seconds: Double, at date: Date) {
        distance += speedKmh() / 3.6 * seconds
        let fix = fix(at: date)
        for continuation in continuations.values {
            continuation.yield(fix)
        }
    }

    func fix(at date: Date) -> LocationFix {
        let position = DemoRoute.position(atDistance: distance)
        return LocationFix(
            timestamp: date,
            latitude: position.coordinate.latitude,
            longitude: position.coordinate.longitude,
            speedKmh: speedKmh(),
            course: position.course,
            horizontalAccuracy: Self.accuracyMetres
        )
    }
}

final class DemoPlaceGeocoder: PlaceGeocoder {
    static let name = "Sample spot"

    func placeName(latitude: Double, longitude: Double) async -> String? {
        Self.name
    }
}
