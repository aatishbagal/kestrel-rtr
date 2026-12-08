import CoreLocation
import Foundation

// Uses its own CLLocationManager so ride recording's updates are never switched off by navigation.
// Authorisation stays with the app, which passes its request in.
@MainActor
public final class CoreLocationSampleProvider: NSObject, LocationSampleProvider {
    private let manager = CLLocationManager()
    private let requestAuthorization: @MainActor () -> Void
    private var continuation: AsyncStream<LocationSample>.Continuation?
    private var streamID = UUID()

    public init(requestAuthorization: @escaping @MainActor () -> Void) {
        self.requestAuthorization = requestAuthorization
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
    }

    public func samples() -> AsyncStream<LocationSample> {
        continuation?.finish()
        let (stream, continuation) = AsyncStream.makeStream(of: LocationSample.self, bufferingPolicy: .bufferingNewest(8))
        let id = UUID()
        streamID = id
        self.continuation = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.streamID == id else { return }
                self.stopUpdating()
            }
        }
        requestAuthorization()
        startUpdating()
        return stream
    }

    private func startUpdating() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    private func stopUpdating() {
        continuation = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    private func publish(_ samples: [LocationSample]) {
        for sample in samples {
            continuation?.yield(sample)
        }
    }
}

extension CoreLocationSampleProvider: CLLocationManagerDelegate {
    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let samples = locations.map(LocationSample.init)
        MainActor.assumeIsolated {
            publish(samples)
        }
    }

    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            if continuation != nil {
                startUpdating()
            }
        }
    }
}

extension LocationSample {
    init(_ location: CLLocation) {
        self.init(
            coordinate: GeoCoordinate(location.coordinate),
            horizontalAccuracy: location.horizontalAccuracy,
            speed: location.speed >= 0 ? location.speed : nil,
            course: location.course >= 0 ? location.course : nil,
            timestamp: location.timestamp
        )
    }
}
