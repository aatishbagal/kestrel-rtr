import Foundation

// Named LocationSampleProvider because the app target already has its own LocationProvider protocol.
@MainActor
public protocol LocationSampleProvider: AnyObject {
    func samples() -> AsyncStream<LocationSample>
    func guidanceDidReroute(to route: Route)
}

extension LocationSampleProvider {
    public func guidanceDidReroute(to route: Route) {}
}
