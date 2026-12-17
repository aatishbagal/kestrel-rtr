import BikeProtocol
import Foundation

// How the mock bike behaves. Developer mode uses automatic: it connects, rides, drops out and switches off on
// its own, to exercise every state. Demo mode uses onRequest: it connects once, stays connected with readable
// fuel, and rides only while asked to.
public enum MockBikeBehaviour: Hashable, Sendable {
    case automatic
    case onRequest(odometerKm: Double, fuelLitres: Double)
}

struct MockRideSimulator {
    static let gearCount = 5
    static let redlineRPM = 10_000
    static let maxSpeedKmh = 125.0
    static let kmhPerThousandRPM: [Double] = [4.5, 6.8, 9.4, 11.2, 13.4]
    static let tankLitres = 12.0
    static let fuelBarCount = BikeTelemetry.fuelBarCount
    static let lowFuelBars = 2
    static let unreadableFuelChance = 0.15
    static let unreadableFuelBytes: [UInt8] = [N112Record.fuelNoReading, 0, UInt8(BikeTelemetry.fuelBarCount + 1)]
    static let kmPerLitre = 38.0
    static let idleLitresPerHour = 0.25
    static let odometerStartRangeKm = 800.0...42_000.0
    static let topSpeedStartRangeKmh = 60...118
    // The warning byte alternates between these on every notification, as captured.
    static let warningCodes = (0, 2)
    // The mode button steps through the modes in this order on the bike (R.3): Sport, Rain, Urban, Sport.
    static let ridingModeOrder: [RidingMode] = [.sport, .rain, .urban]
    static let ridingModeChangeChance = 0.5

    private struct RideStyle {
        var idleRPM: Double
        var launchRPM: Double
        var upshiftRPM: Double
        var downshiftRPM: Double
        var accelerationKmhPerSecond: Double
        var brakingKmhPerSecond: Double
        var topCruiseKmh: Double
        var segmentCount: Int
        var dropoutSegment: Int?

        static func random(using rng: inout SeededGenerator) -> RideStyle {
            let upshiftRPM = Double.random(in: 2600...7500, using: &rng)
            let segmentCount = Int.random(in: 2...4, using: &rng)
            let dropsOut = Double.random(in: 0...1, using: &rng) < 0.2
            return RideStyle(
                idleRPM: .random(in: 1350...1550, using: &rng),
                launchRPM: .random(in: 2200...3200, using: &rng),
                upshiftRPM: upshiftRPM,
                downshiftRPM: upshiftRPM * 0.55,
                accelerationKmhPerSecond: .random(in: 4...9, using: &rng),
                brakingKmhPerSecond: .random(in: 7...14, using: &rng),
                topCruiseKmh: .random(in: 45...110, using: &rng),
                segmentCount: segmentCount,
                dropoutSegment: dropsOut ? .random(in: 1...segmentCount, using: &rng) : nil
            )
        }
    }

    private enum Phase {
        case ignitionOff(remaining: Double)
        case connecting(remaining: Double, succeeds: Bool)
        case ignitionOn(remaining: Double)
        case idlingBeforeRide(remaining: Double)
        case accelerating(target: Double)
        case cruising(target: Double, remaining: Double)
        case braking
        case stopped(remaining: Double)
        case idlingAfterRide(remaining: Double)
        case engineOff(remaining: Double)
    }

    private(set) var status = BikeStatus.disconnected

    private var rng: SeededGenerator
    private var style: RideStyle
    private var phase = Phase.ignitionOff(remaining: 0)
    private var segmentsRemaining = 0
    private var speed = 0.0
    private var gear = 0
    private var rpm = 0

    private var clusterRNG: SeededGenerator
    private var fuelRNG: SeededGenerator
    // Its own generator, so adding the mode leaves every other simulated value as it was for a given seed.
    private var modeRNG: SeededGenerator
    private var ridingMode = RidingMode.sport
    private var unreadableFuel: UInt8?
    private var pipeline: MockN112Pipeline
    private var odometerKm: Double
    private var fuelLitres: Double
    private var rideDistanceKm = 0.0
    private var rideMovingSeconds = 0.0
    private var topSpeedKmh: Int
    private var speedMissingRemaining = 0.0
    private var warningCode = 0
    private let ridesOnRequest: Bool
    private var isRideRequested = false

    init(seed: UInt64, behaviour: MockBikeBehaviour = .automatic) {
        ridesOnRequest = behaviour != .automatic
        rng = SeededGenerator(seed: seed)
        style = .random(using: &rng)
        clusterRNG = SeededGenerator(seed: seed ^ 0x4E31_3132_4D4F_434B)
        fuelRNG = SeededGenerator(seed: seed ^ 0x4655_454C_0000_0000)
        modeRNG = SeededGenerator(seed: seed ^ 0x4D4F_4445_0000_0000)
        pipeline = MockN112Pipeline(seed: seed ^ 0x4348_554E_4B53_0000)
        odometerKm = Double.random(in: Self.odometerStartRangeKm, using: &clusterRNG)
        topSpeedKmh = Int.random(in: Self.topSpeedStartRangeKmh, using: &clusterRNG)
        fuelLitres = 0
        fuelLitres = startingFuelLitres()
        if case .onRequest(let odometerKm, let fuelLitres) = behaviour {
            self.odometerKm = odometerKm
            self.fuelLitres = min(max(fuelLitres, 0), Self.tankLitres)
            ridingMode = .urban
        }
        restart()
    }

    mutating func restart() {
        speed = 0
        gear = 0
        rpm = 0
        phase = .ignitionOff(remaining: ridesOnRequest ? 0 : random(2...4))
        status = .disconnected
        pipeline.reset()
    }

    // On request only. Asking before the bike is connected starts the ride once it is. Ending it puts the bike
    // at a standstill at once, with its engine running.
    mutating func setRideRequested(_ isRequested: Bool) {
        guard ridesOnRequest, isRequested != isRideRequested else { return }
        isRideRequested = isRequested
        switch phase {
        case .ignitionOff, .connecting, .ignitionOn, .engineOff:
            break
        default:
            if isRequested {
                pullAway()
            } else {
                speed = 0
                gear = 0
                phase = .idlingBeforeRide(remaining: 0)
            }
        }
    }

    mutating func advance(by seconds: Double, at date: Date) {
        switch phase {
        case .ignitionOff(let remaining):
            if remaining > seconds {
                phase = .ignitionOff(remaining: remaining - seconds)
            } else {
                phase = ridesOnRequest
                    ? .connecting(remaining: 1, succeeds: true)
                    : .connecting(remaining: random(1.5...3), succeeds: chance(0.85))
                pipeline.reset()
            }

        case .connecting(let remaining, let succeeds):
            if remaining > seconds {
                phase = .connecting(remaining: remaining - seconds, succeeds: succeeds)
            } else if succeeds {
                style = .random(using: &rng)
                segmentsRemaining = style.segmentCount
                startIgnitionCycle()
                phase = .ignitionOn(remaining: random(2...4))
            } else {
                phase = .ignitionOff(remaining: random(2...4))
            }

        case .ignitionOn(let remaining):
            if remaining > seconds {
                phase = .ignitionOn(remaining: remaining - seconds)
            } else {
                phase = .idlingBeforeRide(remaining: ridesOnRequest ? 0 : random(3...6))
            }

        case .idlingBeforeRide(let remaining):
            if remaining > seconds {
                phase = .idlingBeforeRide(remaining: remaining - seconds)
            } else if !ridesOnRequest || isRideRequested {
                pullAway()
            }

        case .stopped(let remaining):
            if remaining > seconds {
                phase = .stopped(remaining: remaining - seconds)
            } else {
                pullAway()
            }

        case .accelerating(let target):
            let taper = max(0.3, 1 - speed / 150)
            speed += style.accelerationKmhPerSecond * taper * seconds
            if speed >= target {
                speed = target
                phase = .cruising(target: target, remaining: random(8...20))
            }

        case .cruising(let target, let remaining):
            speed += ((target - speed) * 0.3 + random(-4...4)) * seconds
            if remaining > seconds {
                phase = .cruising(target: target, remaining: remaining - seconds)
            } else if !ridesOnRequest, style.dropoutSegment == segmentsRemaining {
                speed = 0
                gear = 0
                phase = .ignitionOff(remaining: random(1.5...3))
            } else {
                phase = .braking
            }

        case .braking:
            speed -= style.brakingKmhPerSecond * seconds
            if speed <= 0 {
                speed = 0
                segmentsRemaining -= 1
                if segmentsRemaining > 0 || ridesOnRequest {
                    gear = chance(0.5) ? 0 : 1
                    phase = .stopped(remaining: random(3...8))
                } else {
                    gear = 0
                    phase = .idlingAfterRide(remaining: random(3...5))
                }
            }

        case .idlingAfterRide(let remaining):
            if remaining > seconds {
                phase = .idlingAfterRide(remaining: remaining - seconds)
            } else {
                phase = .engineOff(remaining: random(2...4))
            }

        case .engineOff(let remaining):
            if remaining > seconds {
                phase = .engineOff(remaining: remaining - seconds)
            } else {
                phase = .ignitionOff(remaining: random(3...6))
            }
        }

        speed = min(max(speed, 0), Self.maxSpeedKmh)
        updateDrivetrain()
        updateCluster(over: seconds)
        status = makeStatus(at: date)
    }

    // The notification-sized chunks behind the latest status, empty while not connected.
    var lastChunks: [[UInt8]] {
        status.connection == .connected ? pipeline.lastChunks : []
    }

    var lastFuelAnomalies: [[UInt8]] {
        status.connection == .connected ? pipeline.lastFuelAnomalies : []
    }

    private var isEngineRunning: Bool {
        switch phase {
        case .ignitionOff, .connecting, .ignitionOn, .engineOff: false
        default: true
        }
    }

    private var isCruising: Bool {
        if case .cruising = phase { true } else { false }
    }

    private var isBraking: Bool {
        if case .braking = phase { true } else { false }
    }

    private var isLaunching: Bool {
        if case .accelerating = phase { gear == 1 && speed < 12 } else { false }
    }

    // Riders change mode while stopped: half the time the mode steps on before pulling away, so a simulated
    // ride shows changes within one connection.
    private mutating func pullAway() {
        if Double.random(in: 0...1, using: &modeRNG) < Self.ridingModeChangeChance {
            stepRidingMode()
        }
        gear = 1
        phase = .accelerating(target: random(20...style.topCruiseKmh))
    }

    private mutating func updateDrivetrain() {
        guard isEngineRunning else {
            rpm = 0
            return
        }
        guard speed >= 1 else {
            rpm = jittered(style.idleRPM)
            return
        }

        gear = max(gear, 1)
        if !isBraking, gear < Self.gearCount, engineRPM(inGear: gear) > style.upshiftRPM {
            gear += 1
        }
        let downshiftRPM = isBraking ? max(style.downshiftRPM, 2600) : style.downshiftRPM
        if gear > 1, engineRPM(inGear: gear) < downshiftRPM {
            gear -= 1
        }

        var target = max(engineRPM(inGear: gear), style.idleRPM)
        if isLaunching {
            target = max(target, style.launchRPM)
        }
        rpm = jittered(target)
    }

    private func engineRPM(inGear gear: Int) -> Double {
        speed / Self.kmhPerThousandRPM[gear - 1] * 1000
    }

    private mutating func jittered(_ value: Double) -> Int {
        min(Int((value + random(-40...40)).rounded()), Self.redlineRPM)
    }

    private mutating func stepRidingMode() {
        let index = Self.ridingModeOrder.firstIndex(of: ridingMode) ?? 0
        ridingMode = Self.ridingModeOrder[(index + 1) % Self.ridingModeOrder.count]
    }

    private mutating func startIgnitionCycle() {
        ridingMode = Self.ridingModeOrder.randomElement(using: &modeRNG) ?? .sport
        rideDistanceKm = 0
        rideMovingSeconds = 0
        speedMissingRemaining = 0
        warningCode = Self.warningCodes.0
        guard !ridesOnRequest else { return }
        if clusterChance(0.25) {
            fuelLitres = max(fuelLitres, Double.random(in: 6...Self.tankLitres, using: &clusterRNG))
        }
        unreadableFuel = Double.random(in: 0...1, using: &fuelRNG) < Self.unreadableFuelChance
            ? Self.unreadableFuelBytes.randomElement(using: &fuelRNG)
            : nil
    }

    private mutating func startingFuelLitres() -> Double {
        clusterChance(0.2)
            ? Double.random(in: 0.3...1.4, using: &clusterRNG)
            : Double.random(in: 1.5...Self.tankLitres, using: &clusterRNG)
    }

    private mutating func updateCluster(over seconds: Double) {
        let distance = speed * seconds / 3600
        // The automatic mock sends its odometer once per connection. This one stays connected, so it sends each change.
        if ridesOnRequest, Int((odometerKm + distance) * 10) != Int(odometerKm * 10) {
            pipeline.repeatSnapshot()
        }
        odometerKm += distance
        if speed >= 1 {
            rideDistanceKm += distance
            rideMovingSeconds += seconds
            topSpeedKmh = max(topSpeedKmh, Int(speed.rounded()))
        }
        if isEngineRunning {
            fuelLitres -= distance / Self.kmPerLitre + Self.idleLitresPerHour * seconds / 3600
            fuelLitres = max(fuelLitres, 0)
        }

        speedMissingRemaining = max(speedMissingRemaining - seconds, 0)
        if !ridesOnRequest, isCruising, speedMissingRemaining == 0, clusterChance(0.02 * seconds) {
            speedMissingRemaining = Double.random(in: 0.5...1.5, using: &clusterRNG)
        }

        warningCode = warningCode == Self.warningCodes.0 ? Self.warningCodes.1 : Self.warningCodes.0
    }

    var clusterReading: MockClusterReading {
        let fuelBars = Int((fuelLitres / Self.tankLitres * Double(Self.fuelBarCount)).rounded(.up))
        let averageSpeed = rideMovingSeconds > 0 ? rideDistanceKm / (rideMovingSeconds / 3600) : 0
        return MockClusterReading(
            speedKmh: Int(speed.rounded()),
            speedMissing: speedMissingRemaining > 0,
            rpm: rpm,
            gear: gear,
            odometerTenthsKm: Int(odometerKm * 10),
            fuelBars: min(max(fuelBars, 1), Self.fuelBarCount),
            unreadableFuel: unreadableFuel,
            topSpeedKmh: topSpeedKmh,
            averageSpeedKmh: Int(averageSpeed.rounded()),
            warningCode: warningCode,
            ridingMode: ridingMode.raw
        )
    }

    private mutating func makeStatus(at date: Date) -> BikeStatus {
        switch phase {
        case .ignitionOff:
            .disconnected
        case .connecting:
            BikeStatus(connection: .connecting)
        default:
            BikeStatus(connection: .connected, telemetry: pipeline.decode(clusterReading, at: date))
        }
    }

    private mutating func random(_ range: ClosedRange<Double>) -> Double {
        Double.random(in: range, using: &rng)
    }

    private mutating func chance(_ probability: Double) -> Bool {
        random(0...1) < probability
    }

    private mutating func clusterChance(_ probability: Double) -> Bool {
        Double.random(in: 0...1, using: &clusterRNG) < probability
    }
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
