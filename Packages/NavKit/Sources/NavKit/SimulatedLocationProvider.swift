import Foundation

public struct SeededGenerator: RandomNumberGenerator, Hashable, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

public struct RouteReplay: Sendable {
    public enum Side: String, CaseIterable, Hashable, Sendable {
        case left
        case right
    }

    public struct Options: Hashable, Sendable {
        public static let defaultSpeed = 40 / 3.6

        public var speed = defaultSpeed
        public var noise = 0.0
        public var accuracy = 5.0
        public var startOffset = 0.0
        public var sampleInterval: TimeInterval = 1
        public var lateralSpeed = 6.0
        public var seed: UInt64 = 1

        public init(
            speed: Double = defaultSpeed,
            noise: Double = 0,
            accuracy: Double = 5,
            startOffset: Double = 0,
            sampleInterval: TimeInterval = 1,
            lateralSpeed: Double = 6,
            seed: UInt64 = 1
        ) {
            self.speed = speed
            self.noise = noise
            self.accuracy = accuracy
            self.startOffset = startOffset
            self.sampleInterval = sampleInterval
            self.lateralSpeed = lateralSpeed
            self.seed = seed
        }
    }

    public var options: Options
    public private(set) var route: Route
    public private(set) var geometry: RouteGeometry
    public private(set) var distanceAlong: Double
    public private(set) var lateralOffset = 0.0
    public private(set) var targetLateralOffset = 0.0
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var isFinished = false
    public let startDate: Date
    private var hasStarted = false
    private var generator: SeededGenerator

    public init(route: Route, options: Options = Options(), startDate: Date) {
        self.route = route
        self.options = options
        self.startDate = startDate
        geometry = RouteGeometry(coordinates: route.coordinates)
        distanceAlong = min(max(options.startOffset, 0), geometry.length)
        generator = SeededGenerator(seed: options.seed)
    }

    public var isDeviating: Bool {
        targetLateralOffset != 0 || lateralOffset != 0
    }

    public mutating func deviate(by distance: Double, to side: Side) {
        targetLateralOffset = side == .right ? abs(distance) : -abs(distance)
    }

    public mutating func returnToRoute() {
        targetLateralOffset = 0
    }

    public mutating func follow(_ route: Route) {
        self.route = route
        geometry = RouteGeometry(coordinates: route.coordinates)
        distanceAlong = 0
        lateralOffset = 0
        targetLateralOffset = 0
        isFinished = false
    }

    public mutating func nextSample() -> LocationSample? {
        guard !isFinished, let first = geometry.coordinates.first else { return nil }
        if hasStarted {
            let interval = options.sampleInterval
            elapsed += interval
            distanceAlong = min(distanceAlong + max(options.speed, 0) * interval, geometry.length)
            let lateralStep = options.lateralSpeed * interval
            let gap = targetLateralOffset - lateralOffset
            lateralOffset = abs(gap) <= lateralStep ? targetLateralOffset : lateralOffset + (gap > 0 ? lateralStep : -lateralStep)
        }
        hasStarted = true

        let onRoute = geometry.coordinate(atDistance: distanceAlong) ?? first
        let course = geometry.bearing(atDistance: distanceAlong) ?? 0
        var coordinate = onRoute
        if lateralOffset != 0 {
            coordinate = GeoMath.destination(from: coordinate, bearing: course + (lateralOffset > 0 ? 90 : -90), distance: abs(lateralOffset))
        }
        if options.noise > 0 {
            let bearing = Double.random(in: 0..<360, using: &generator)
            let distance = options.noise * Double.random(in: 0...1, using: &generator).squareRoot()
            coordinate = GeoMath.destination(from: coordinate, bearing: bearing, distance: distance)
        }
        if distanceAlong >= geometry.length, lateralOffset == 0, targetLateralOffset == 0 {
            isFinished = true
        }
        return LocationSample(
            coordinate: coordinate,
            horizontalAccuracy: options.accuracy,
            speed: max(options.speed, 0),
            course: course,
            timestamp: startDate.addingTimeInterval(elapsed)
        )
    }
}

@MainActor
@Observable
public final class SimulatedLocationProvider: LocationSampleProvider {
    public static let playbackRates: [Double] = [1, 2, 4, 8]
    public static let pausedPollInterval = Duration.milliseconds(100)

    public private(set) var replay: RouteReplay
    public private(set) var latestSample: LocationSample?
    public private(set) var isPaused = false
    public private(set) var isFinished = false
    public var followsReroutes = true

    private var clampedPlaybackRate = 1.0

    public var playbackRate: Double {
        get { clampedPlaybackRate }
        set { clampedPlaybackRate = min(max(newValue, 1), Self.playbackRates.last ?? 1) }
    }

    public var speed: Double {
        get { replay.options.speed }
        set { replay.options.speed = max(newValue, 0) }
    }

    public var noise: Double {
        get { replay.options.noise }
        set { replay.options.noise = max(newValue, 0) }
    }

    public var accuracy: Double {
        get { replay.options.accuracy }
        set { replay.options.accuracy = newValue }
    }

    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var continuation: AsyncStream<LocationSample>.Continuation?
    @ObservationIgnored private var streamID = UUID()

    public init(
        route: Route,
        options: RouteReplay.Options = RouteReplay.Options(),
        startDate: Date = .now,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        replay = RouteReplay(route: route, options: options, startDate: startDate)
        self.sleep = sleep
    }

    public func samples() -> AsyncStream<LocationSample> {
        stop()
        let (stream, continuation) = AsyncStream.makeStream(of: LocationSample.self)
        let id = UUID()
        streamID = id
        self.continuation = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.streamID == id else { return }
                self.stop()
            }
        }
        task = Task { [weak self] in
            await self?.run(continuation)
        }
        return stream
    }

    public func pause() {
        isPaused = true
    }

    public func resume() {
        isPaused = false
    }

    public func deviate(by distance: Double, to side: RouteReplay.Side) {
        replay.deviate(by: distance, to: side)
    }

    public func returnToRoute() {
        replay.returnToRoute()
    }

    public func guidanceDidReroute(to route: Route) {
        if followsReroutes {
            replay.follow(route)
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
        continuation?.finish()
        continuation = nil
    }

    private func run(_ continuation: AsyncStream<LocationSample>.Continuation) async {
        while !Task.isCancelled {
            if isPaused {
                guard (try? await sleep(Self.pausedPollInterval)) != nil else { return }
                continue
            }
            guard let sample = replay.nextSample() else {
                isFinished = true
                continuation.finish()
                return
            }
            latestSample = sample
            continuation.yield(sample)
            let interval = replay.options.sampleInterval / playbackRate
            guard (try? await sleep(.seconds(interval))) != nil else { return }
        }
    }
}
