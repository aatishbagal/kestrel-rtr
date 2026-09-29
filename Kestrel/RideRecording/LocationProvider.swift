import CoreLocation
import Foundation

nonisolated struct LocationFix: Hashable, Sendable {
    var timestamp: Date
    var latitude: Double
    var longitude: Double
    var speedKmh: Double?
    var course: Double?
    var horizontalAccuracy: Double
}

nonisolated extension LocationFix {
    init(_ location: CLLocation) {
        self.init(
            timestamp: location.timestamp,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            speedKmh: location.speed >= 0 ? location.speed * 3.6 : nil,
            course: location.course >= 0 ? location.course : nil,
            horizontalAccuracy: location.horizontalAccuracy
        )
    }
}

@MainActor
protocol LocationProvider: AnyObject {
    func requestAuthorization()
    func setUpdating(_ isUpdating: Bool)
    func locationUpdates() -> AsyncStream<LocationFix>
}

@MainActor
final class CoreLocationProvider: NSObject, LocationProvider {
    private let manager = CLLocationManager()
    private var wantsUpdates = false
    private var isUpdating = false
    private var continuations: [UUID: AsyncStream<LocationFix>.Continuation] = [:]

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
    }

    func requestAuthorization() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestAlwaysAuthorization()
        }
    }

    func setUpdating(_ isUpdating: Bool) {
        wantsUpdates = isUpdating
        applyUpdatingState()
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

    private var isAuthorized: Bool {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: true
        default: false
        }
    }

    private func applyUpdatingState() {
        if wantsUpdates, isAuthorized, !isUpdating {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
            isUpdating = true
        } else if !(wantsUpdates && isAuthorized), isUpdating {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            isUpdating = false
        }
    }

    private func publish(_ fixes: [LocationFix]) {
        for fix in fixes {
            for continuation in continuations.values {
                continuation.yield(fix)
            }
        }
    }
}

extension CoreLocationProvider: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fixes = locations.map(LocationFix.init)
        MainActor.assumeIsolated {
            publish(fixes)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            applyUpdatingState()
        }
    }
}
