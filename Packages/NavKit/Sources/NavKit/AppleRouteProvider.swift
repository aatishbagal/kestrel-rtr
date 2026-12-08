import Foundation
import MapKit

// MapKit has no motorcycle mode, so routes use automobile directions.
public struct AppleRouteProvider: RouteProvider {
    static let offlineURLErrorCodes: Set<Int> = [
        NSURLErrorNotConnectedToInternet,
        NSURLErrorNetworkConnectionLost,
        NSURLErrorTimedOut,
        NSURLErrorCannotFindHost,
        NSURLErrorCannotConnectToHost,
        NSURLErrorDNSLookupFailed,
        NSURLErrorInternationalRoamingOff,
        NSURLErrorDataNotAllowed,
    ]

    public init() {}

    public func routes(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions) async throws(RouteError) -> [Route] {
        // MKDirections.cancel() is safe to call from the cancellation handler's thread.
        nonisolated(unsafe) let directions = MKDirections(request: Self.request(from: origin, to: destination, options: options))
        let response: MKDirections.Response
        do {
            response = try await withTaskCancellationHandler {
                try await directions.calculate()
            } onCancel: {
                directions.cancel()
            }
        } catch {
            throw Self.routeError(for: error)
        }
        let routes = response.routes.map(Route.init)
        guard !routes.isEmpty else { throw .noRoute }
        return routes
    }

    static func request(from origin: GeoCoordinate, to destination: GeoCoordinate, options: RouteOptions) -> MKDirections.Request {
        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(latitude: origin.latitude, longitude: origin.longitude), address: nil)
        request.destination = MKMapItem(location: CLLocation(latitude: destination.latitude, longitude: destination.longitude), address: nil)
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        request.tollPreference = options.avoidTolls ? .avoid : .any
        request.highwayPreference = options.avoidHighways ? .avoid : .any
        return request
    }

    static func routeError(for error: any Error) -> RouteError {
        if error is CancellationError {
            return .cancelled
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            if nsError.code == NSURLErrorCancelled {
                return .cancelled
            }
            return offlineURLErrorCodes.contains(nsError.code) ? .offline : .unknown
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? any Error {
            let underlyingError = routeError(for: underlying)
            if underlyingError == .offline || underlyingError == .cancelled {
                return underlyingError
            }
        }
        guard nsError.domain == MKErrorDomain, let code = MKError.Code(rawValue: UInt(nsError.code)) else {
            return .unknown
        }
        switch code {
        case .directionsNotFound, .placemarkNotFound:
            return .noRoute
        case .loadingThrottled:
            return .throttled
        default:
            return .unknown
        }
    }
}

extension Route {
    init(_ route: MKRoute) {
        self.init(
            name: route.name,
            coordinates: route.polyline.geoCoordinates,
            distance: route.distance,
            expectedTravelTime: route.expectedTravelTime,
            steps: route.steps.map(RouteStep.init),
            hasTolls: route.hasTolls,
            hasHighways: route.hasHighways
        )
    }
}

extension RouteStep {
    // MapKit steps carry no separate street name, so streetName stays nil for Apple routes.
    init(_ step: MKRoute.Step) {
        let coordinates = step.polyline.geoCoordinates
        self.init(
            instructions: step.instructions,
            distance: step.distance,
            coordinate: coordinates.first ?? GeoCoordinate(step.polyline.coordinate)
        )
    }
}

extension MKMultiPoint {
    var geoCoordinates: [GeoCoordinate] {
        var coordinates = [CLLocationCoordinate2D](repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coordinates, range: NSRange(location: 0, length: pointCount))
        return coordinates.map(GeoCoordinate.init)
    }
}
