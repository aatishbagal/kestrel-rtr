import Foundation
import NavKit

@MainActor
@Observable
final class NavigationSimulator {
    enum RerouteBehaviour: String, CaseIterable, Identifiable {
        case route, offline, throttled, slow

        var id: Self { self }

        var title: String {
            switch self {
            case .route: "Route"
            case .offline: "Offline"
            case .throttled: "Throttled"
            case .slow: "Slow"
            }
        }

        var provider: FakeRouteProvider {
            switch self {
            case .route: FakeRouteProvider(.route)
            case .offline: FakeRouteProvider(.offline)
            case .throttled: FakeRouteProvider(.throttled)
            case .slow: FakeRouteProvider(.slow(FakeRouteProvider.slowDelay))
            }
        }
    }

    struct LoggedEvent: Identifiable {
        let id = UUID()
        let date: Date
        let text: String
    }

    static let speedRange = 10.0...120.0
    static let speedStep = 10.0
    static let noiseOptions = [0.0, 5, 15, 30]
    static let accuracyOptions = [5.0, 20, 60]
    static let deviationOptions = [60.0, 120, 250]
    static let startOffsetStep = 100.0
    static let seed: UInt64 = 1
    static let logLimit = 200

    var speedKmh = RouteReplay.Options.defaultSpeed * 3.6 {
        didSet { provider?.speed = speedKmh / 3.6 }
    }
    var playbackRate = 1.0 {
        didSet { provider?.playbackRate = playbackRate }
    }
    var noise = 0.0 {
        didSet { provider?.noise = noise }
    }
    var accuracy = 5.0 {
        didSet { provider?.accuracy = accuracy }
    }
    var followsReroutes = true {
        didSet { provider?.followsReroutes = followsReroutes }
    }
    var startOffset = 0.0
    var deviationDistance = 120.0
    var deviationSide = RouteReplay.Side.right
    var rerouteBehaviour = RerouteBehaviour.route

    private(set) var engine: GuidanceEngine?
    private(set) var provider: SimulatedLocationProvider?
    private(set) var log: [LoggedEvent] = []

    @ObservationIgnored private var eventTask: Task<Void, Never>?

    var isRunning: Bool {
        engine?.isRunning == true
    }

    func start(route: Route, destination: NavigationDestination) {
        stop()
        log = []
        let provider = SimulatedLocationProvider(
            route: route,
            options: RouteReplay.Options(
                speed: speedKmh / 3.6,
                noise: noise,
                accuracy: accuracy,
                startOffset: startOffset,
                seed: Self.seed
            )
        )
        provider.playbackRate = playbackRate
        provider.followsReroutes = followsReroutes
        let engine = GuidanceEngine(route: route, destination: destination.coordinate, routeProvider: rerouteBehaviour.provider)
        let events = engine.events()
        eventTask = Task { [weak self] in
            for await event in events {
                self?.record(event)
            }
        }
        engine.start(with: provider)
        self.provider = provider
        self.engine = engine
    }

    func stop() {
        engine?.stop()
        provider?.stop()
    }

    func togglePause() {
        guard let provider else { return }
        if provider.isPaused {
            provider.resume()
        } else {
            provider.pause()
        }
    }

    func deviate() {
        provider?.deviate(by: deviationDistance, to: deviationSide)
    }

    func returnToRoute() {
        provider?.returnToRoute()
    }

    private func record(_ event: GuidanceEvent) {
        log.insert(LoggedEvent(date: event.date, text: event.kind.logText), at: 0)
        if log.count > Self.logLimit {
            log.removeLast(log.count - Self.logLimit)
        }
    }
}

extension GuidanceEvent.Kind {
    var logText: String {
        switch self {
        case .approachingManeuver(let maneuver, let announcementDistance, let distance):
            "Approaching \(maneuver.type.inlineTitle) (step \(maneuver.stepIndex)), \(Int(announcementDistance)) m tier at \(Int(distance.rounded())) m"
        case .maneuverNow(let maneuver):
            "\(maneuver.type.title) now (step \(maneuver.stepIndex))"
        case .passedManeuver(let maneuver):
            "Passed \(maneuver.type.inlineTitle) (step \(maneuver.stepIndex))"
        case .offRoute:
            "Off route"
        case .rerouting:
            "Rerouting"
        case .rerouted:
            "Rerouted"
        case .rerouteFailed(let error):
            "Reroute failed: \(error.title)"
        case .arrived:
            "Arrived"
        }
    }
}

extension ManeuverType {
    var inlineTitle: String {
        self == .uTurn ? title : title.lowercased()
    }
}
