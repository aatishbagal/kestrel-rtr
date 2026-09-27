struct MockRideSimulator {
    static let gearCount = 5
    static let redlineRPM = 10_000
    static let maxSpeedKmh = 125.0
    static let kmhPerThousandRPM: [Double] = [4.5, 6.8, 9.4, 11.2, 13.4]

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

    init(seed: UInt64) {
        rng = SeededGenerator(seed: seed)
        style = .random(using: &rng)
        restart()
    }

    mutating func restart() {
        speed = 0
        gear = 0
        rpm = 0
        phase = .ignitionOff(remaining: random(2...4))
        status = .disconnected
    }

    mutating func advance(by seconds: Double) {
        switch phase {
        case .ignitionOff(let remaining):
            if remaining > seconds {
                phase = .ignitionOff(remaining: remaining - seconds)
            } else {
                phase = .connecting(remaining: random(1.5...3), succeeds: chance(0.85))
            }

        case .connecting(let remaining, let succeeds):
            if remaining > seconds {
                phase = .connecting(remaining: remaining - seconds, succeeds: succeeds)
            } else if succeeds {
                style = .random(using: &rng)
                segmentsRemaining = style.segmentCount
                phase = .ignitionOn(remaining: random(2...4))
            } else {
                phase = .ignitionOff(remaining: random(2...4))
            }

        case .ignitionOn(let remaining):
            if remaining > seconds {
                phase = .ignitionOn(remaining: remaining - seconds)
            } else {
                phase = .idlingBeforeRide(remaining: random(3...6))
            }

        case .idlingBeforeRide(let remaining):
            if remaining > seconds {
                phase = .idlingBeforeRide(remaining: remaining - seconds)
            } else {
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
            } else if style.dropoutSegment == segmentsRemaining {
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
                if segmentsRemaining > 0 {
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
        status = makeStatus()
    }

    private var isEngineRunning: Bool {
        switch phase {
        case .ignitionOff, .connecting, .ignitionOn, .engineOff: false
        default: true
        }
    }

    private var isBraking: Bool {
        if case .braking = phase { true } else { false }
    }

    private var isLaunching: Bool {
        if case .accelerating = phase { gear == 1 && speed < 12 } else { false }
    }

    private mutating func pullAway() {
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

    private func makeStatus() -> BikeStatus {
        switch phase {
        case .ignitionOff:
            .disconnected
        case .connecting:
            BikeStatus(connection: .connecting)
        default:
            BikeStatus(
                connection: .connected,
                telemetry: BikeTelemetry(
                    speedKmh: Int(speed.rounded()),
                    rpm: rpm,
                    gear: gear == 0 ? .neutral : .engaged(gear)
                )
            )
        }
    }

    private mutating func random(_ range: ClosedRange<Double>) -> Double {
        Double.random(in: range, using: &rng)
    }

    private mutating func chance(_ probability: Double) -> Bool {
        random(0...1) < probability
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
