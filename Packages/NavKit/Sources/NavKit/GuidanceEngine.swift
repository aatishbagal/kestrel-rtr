import Foundation

@MainActor
@Observable
public final class GuidanceEngine {
    struct Announcement: Hashable {
        enum Kind: Hashable {
            case distance(Double)
            case now
            case passed
        }

        var maneuverIndex: Int
        var kind: Kind
    }

    public private(set) var route: Route
    public private(set) var maneuvers: [Maneuver]
    public private(set) var state: GuidanceState
    public private(set) var isRunning = false

    public let destination: GeoCoordinate
    public let options: RouteOptions
    public let configuration: GuidanceConfiguration

    @ObservationIgnored private let routeProvider: any RouteProvider
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var follower: RouteFollower
    @ObservationIgnored private var status = RouteStatus.onRoute
    @ObservationIgnored private var currentStepIndex = 0
    @ObservationIgnored private var distanceFromRoute: Double?
    @ObservationIgnored private var consecutiveAwaySamples = 0
    @ObservationIgnored private var lastSample: LocationSample?
    @ObservationIgnored private var announced: Set<Announcement> = []
    @ObservationIgnored private var rerouteFailures = 0
    @ObservationIgnored private var lastRerouteRequest: Date?
    @ObservationIgnored private var rerouteNotBefore: Date?
    @ObservationIgnored private var rerouteGeneration = 0
    @ObservationIgnored private(set) var rerouteTask: Task<Void, Never>?
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var locationProvider: (any LocationSampleProvider)?
    @ObservationIgnored private var subscribers: [UUID: AsyncStream<GuidanceEvent>.Continuation] = [:]
    @ObservationIgnored private var hasStopped = false

    public init(
        route: Route,
        destination: GeoCoordinate,
        options: RouteOptions = RouteOptions(),
        routeProvider: any RouteProvider,
        configuration: GuidanceConfiguration = .standard,
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        let geometry = RouteGeometry(coordinates: route.coordinates)
        self.route = route
        self.destination = destination
        self.options = options
        self.routeProvider = routeProvider
        self.configuration = configuration
        self.now = now
        follower = RouteFollower(geometry: geometry, configuration: configuration)
        maneuvers = ManeuverClassifier.maneuvers(for: route, geometry: geometry, configuration: configuration)
        state = GuidanceState(
            routeID: route.id,
            status: .onRoute,
            snappedCoordinate: nil,
            distanceAlongRoute: 0,
            remainingDistance: geometry.length,
            remainingTime: route.expectedTravelTime,
            estimatedArrival: now().addingTimeInterval(route.expectedTravelTime),
            currentStepIndex: 0,
            nextManeuver: nil,
            followingManeuver: nil,
            distanceFromRoute: nil,
            speed: nil,
            rerouteFailures: 0
        )
        refreshState()
    }

    public func events() -> AsyncStream<GuidanceEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: GuidanceEvent.self)
        guard !hasStopped else {
            continuation.finish()
            return stream
        }
        let id = UUID()
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.subscribers[id] = nil
            }
        }
        return stream
    }

    public func start(with provider: any LocationSampleProvider) {
        guard runTask == nil, !hasStopped else { return }
        locationProvider = provider
        isRunning = true
        let samples = provider.samples()
        runTask = Task { [weak self] in
            for await sample in samples {
                guard let self else { return }
                self.ingest(sample)
            }
            self?.isRunning = false
        }
    }

    public func stop() {
        runTask?.cancel()
        runTask = nil
        cancelReroute()
        locationProvider = nil
        isRunning = false
        hasStopped = true
        for subscriber in subscribers.values {
            subscriber.finish()
        }
        subscribers = [:]
    }

    public func ingest(_ sample: LocationSample) {
        guard status != .arrived, !hasStopped else { return }
        let isFirstFix = !follower.hasProgress
        switch follower.update(with: sample) {
        case .rejected:
            return
        case .onRoute(let projection):
            lastSample = sample
            distanceFromRoute = projection.distanceFromRoute
            consecutiveAwaySamples = 0
            if status != .onRoute {
                cancelReroute()
                status = .onRoute
                rerouteFailures = 0
            }
            advance(isFirstFix: isFirstFix)
        case .away(let distance):
            lastSample = sample
            distanceFromRoute = distance
            if !isStationary(sample) {
                consecutiveAwaySamples += 1
            }
            if consecutiveAwaySamples >= configuration.offRouteSampleCount {
                if status == .onRoute {
                    status = .offRoute
                    emit(.offRoute)
                }
                requestReroute(from: sample.coordinate)
            }
        }
        refreshState()
    }

    // MARK: Progress and events

    private func advance(isFirstFix: Bool) {
        let along = follower.distanceAlong
        let arriveIndex = maneuvers.count - 1
        while currentStepIndex + 1 < arriveIndex,
              along >= maneuvers[currentStepIndex + 1].distanceAlongRoute + configuration.passedManeuverMargin {
            currentStepIndex += 1
            let key = Announcement(maneuverIndex: currentStepIndex, kind: .passed)
            if !isFirstFix, announced.insert(key).inserted {
                emit(.passedManeuver(maneuvers[currentStepIndex]))
            }
        }

        if follower.geometry.length - along <= configuration.arrivalDistance {
            currentStepIndex = arriveIndex
            status = .arrived
            cancelReroute()
            emit(.arrived)
            return
        }

        let nextIndex = currentStepIndex + 1
        guard nextIndex <= arriveIndex else { return }
        let next = maneuvers[nextIndex]
        let distance = max(next.distanceAlongRoute - along, 0)
        let scale = configuration.speedScale(for: follower.speed ?? lastSample?.speed)
        let tiers = configuration.announcementDistances.map { Announcement(maneuverIndex: nextIndex, kind: .distance($0)) }
        let nowKey = Announcement(maneuverIndex: nextIndex, kind: .now)

        if next.type != .arrive, distance <= configuration.maneuverNowDistance * scale, !announced.contains(nowKey) {
            announced.formUnion(tiers)
            announced.insert(nowKey)
            emit(.maneuverNow(next))
            return
        }

        let crossed = zip(configuration.announcementDistances, tiers).filter { threshold, key in
            distance <= threshold * scale && !announced.contains(key)
        }
        guard let tightest = crossed.min(by: { $0.0 < $1.0 }) else { return }
        announced.formUnion(crossed.map(\.1))
        emit(.approachingManeuver(next, announcementDistance: tightest.0, distance: distance))
    }

    private func isStationary(_ sample: LocationSample) -> Bool {
        guard let speed = sample.speed else { return false }
        return speed < configuration.stationarySpeed
    }

    private func emit(_ kind: GuidanceEvent.Kind) {
        let event = GuidanceEvent(kind, date: now())
        for subscriber in subscribers.values {
            subscriber.yield(event)
        }
    }

    private func refreshState() {
        let geometry = follower.geometry
        let along = follower.distanceAlong
        let remaining = max(geometry.length - along, 0)
        let remainingTime = geometry.length > 0 ? route.expectedTravelTime * remaining / geometry.length : 0
        let next = upcoming(at: currentStepIndex + 1, from: along)
        var following = upcoming(at: currentStepIndex + 2, from: along)
        if let next, let candidate = following,
           candidate.maneuver.distanceAlongRoute - next.maneuver.distanceAlongRoute > configuration.followingManeuverWindow {
            following = nil
        }
        state = GuidanceState(
            routeID: route.id,
            status: status,
            snappedCoordinate: follower.snappedCoordinate,
            distanceAlongRoute: along,
            remainingDistance: remaining,
            remainingTime: remainingTime,
            estimatedArrival: now().addingTimeInterval(remainingTime),
            currentStepIndex: currentStepIndex,
            nextManeuver: status == .arrived ? nil : next,
            followingManeuver: status == .arrived ? nil : following,
            distanceFromRoute: distanceFromRoute,
            speed: follower.speed,
            rerouteFailures: rerouteFailures
        )
    }

    private func upcoming(at index: Int, from along: Double) -> UpcomingManeuver? {
        guard maneuvers.indices.contains(index) else { return nil }
        let maneuver = maneuvers[index]
        return UpcomingManeuver(maneuver: maneuver, distance: max(maneuver.distanceAlongRoute - along, 0))
    }

    // MARK: Rerouting

    private func requestReroute(from origin: GeoCoordinate) {
        guard rerouteTask == nil, status != .arrived else { return }
        let date = now()
        if let lastRerouteRequest, date.timeIntervalSince(lastRerouteRequest) < configuration.minimumRerouteInterval {
            return
        }
        if let rerouteNotBefore, date < rerouteNotBefore {
            return
        }
        lastRerouteRequest = date
        status = .rerouting
        emit(.rerouting)
        rerouteGeneration += 1
        let generation = rerouteGeneration
        rerouteTask = Task { [weak self, routeProvider, destination, options] in
            let result: Result<[Route], RouteError>
            do throws(RouteError) {
                result = .success(try await routeProvider.routes(from: origin, to: destination, options: options))
            } catch {
                result = .failure(error)
            }
            self?.finishReroute(result, generation: generation)
        }
    }

    private func finishReroute(_ result: Result<[Route], RouteError>, generation: Int) {
        guard generation == rerouteGeneration, rerouteTask != nil else { return }
        rerouteTask = nil
        guard status == .rerouting else { return }
        switch result {
        case .success(let routes):
            guard let newRoute = routes.first else {
                failReroute(with: .noRoute)
                return
            }
            replaceRoute(with: newRoute)
            rerouteFailures = 0
            rerouteNotBefore = nil
            status = .onRoute
            emit(.rerouted)
            locationProvider?.guidanceDidReroute(to: newRoute)
        case .failure(let error):
            failReroute(with: error)
        }
        refreshState()
    }

    private func failReroute(with error: RouteError) {
        rerouteFailures += 1
        rerouteNotBefore = now().addingTimeInterval(configuration.rerouteBackoff(afterFailures: rerouteFailures, error: error))
        status = rerouteFailures >= configuration.rerouteFailuresBeforeFailed ? .rerouteFailed : .offRoute
        emit(.rerouteFailed(error))
        refreshState()
    }

    private func cancelReroute() {
        rerouteTask?.cancel()
        rerouteTask = nil
        rerouteGeneration += 1
    }

    private func replaceRoute(with newRoute: Route) {
        let previousManeuvers = maneuvers
        let previousStepIndex = currentStepIndex
        let previousAnnouncements = announced
        let geometry = RouteGeometry(coordinates: newRoute.coordinates)
        route = newRoute
        follower = RouteFollower(geometry: geometry, configuration: configuration, lastTimestamp: follower.lastTimestamp)
        maneuvers = ManeuverClassifier.maneuvers(for: newRoute, geometry: geometry, configuration: configuration)
        currentStepIndex = 0
        consecutiveAwaySamples = 0
        distanceFromRoute = nil
        announced = []
        // A maneuver already announced on the old route keeps its announcements on the new one.
        for (newIndex, maneuver) in maneuvers.enumerated() where newIndex > 0 {
            let match = previousManeuvers.indices.first { oldIndex in
                oldIndex > previousStepIndex
                    && previousManeuvers[oldIndex].type == maneuver.type
                    && GeoMath.distance(previousManeuvers[oldIndex].coordinate, maneuver.coordinate) <= configuration.duplicateManeuverRadius
            }
            guard let match else { continue }
            for announcement in previousAnnouncements where announcement.maneuverIndex == match {
                announced.insert(Announcement(maneuverIndex: newIndex, kind: announcement.kind))
            }
        }
    }
}
