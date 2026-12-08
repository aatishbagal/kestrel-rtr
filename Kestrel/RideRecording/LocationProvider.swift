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
    func currentLocation() async -> LocationFix?
}

@MainActor
final class CoreLocationProvider: NSObject, LocationProvider {
    static let freshFixAge: TimeInterval = 10
    static let currentLocationTimeout = Duration.seconds(15)

    private let manager = CLLocationManager()
    private var wantsUpdates = false
    private var isUpdating = false
    private var latestFix: LocationFix?
    private var continuations: [UUID: AsyncStream<LocationFix>.Continuation] = [:]
    private var currentLocationRequests: [UUID: CheckedContinuation<LocationFix?, Never>] = [:]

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

    func currentLocation() async -> LocationFix? {
        if let latestFix, Date.now.timeIntervalSince(latestFix.timestamp) <= Self.freshFixAge {
            return latestFix
        }
        let id = UUID()
        return await withCheckedContinuation { continuation in
            currentLocationRequests[id] = continuation
            requestCurrentLocation()
            Task {
                try? await Task.sleep(for: Self.currentLocationTimeout)
                currentLocationRequests.removeValue(forKey: id)?.resume(returning: nil)
            }
        }
    }

    var isAuthorizationDenied: Bool {
        switch manager.authorizationStatus {
        case .denied, .restricted: true
        default: false
        }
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
            manager.startUpdatingLocation()
            isUpdating = true
        } else if !(wantsUpdates && isAuthorized), isUpdating {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            isUpdating = false
        }
    }

    // While continuous updates run, the next delivered fix answers the request instead.
    private func requestCurrentLocation() {
        guard !currentLocationRequests.isEmpty else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestAlwaysAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            if !isUpdating {
                manager.requestLocation()
            }
        default:
            resolveCurrentLocationRequests(with: nil)
        }
    }

    private func resolveCurrentLocationRequests(with fix: LocationFix?) {
        let requests = currentLocationRequests
        currentLocationRequests = [:]
        for request in requests.values {
            request.resume(returning: fix)
        }
    }

    private func publish(_ fixes: [LocationFix]) {
        for fix in fixes {
            for continuation in continuations.values {
                continuation.yield(fix)
            }
        }
        if let last = fixes.last {
            latestFix = last
            resolveCurrentLocationRequests(with: last)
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
            requestCurrentLocation()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated {
            if !isUpdating {
                resolveCurrentLocationRequests(with: nil)
            }
        }
    }
}
