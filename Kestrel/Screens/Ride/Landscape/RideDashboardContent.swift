import BikeKit
import BikeProtocol
import Foundation
import NavKit
import RideActivity

// Everything the landscape dashboard shows, worked out from the live services so that each state can be
// tested and previewed without them.
nonisolated struct RideDashboardContent: Equatable {
    enum BikeState: Equatable {
        case live
        case noData
        case connecting
        case disconnected
        case bikeOff
    }

    enum Turn: Equatable {
        case maneuver(symbol: String, value: String, unit: String, street: String, arrival: String, spoken: String)
        case status(title: String, arrival: String?)
        case arrived
    }

    // How long "Arrived" stays before the gear comes back.
    static let arrivedDuration: TimeInterval = 30

    var rideTitle: String
    var rideDetail: String
    var startedAt: Date
    var distanceMetres: Double
    var bike: BikeState
    var speedKmh: Int?
    var rpm: Int?
    var gear: BikeGear?
    var ridingMode: RidingMode?
    var fuel: FuelReading
    var turn: Turn?
    // Nothing in the app supplies this during a ride yet, so its box is hidden.
    var heartRate: Int?

    var statusText: String {
        switch bike {
        case .live, .noData: "Connected"
        case .connecting: "Connecting"
        case .disconnected, .bikeOff: "Disconnected"
        }
    }

    var isConnected: Bool {
        bike == .live || bike == .noData
    }

    var isLowFuel: Bool {
        fuel.litCount == 1
    }

    var gearText: String {
        switch gear {
        case .neutral: "N"
        case .engaged(let number): String(number)
        case nil: "—"
        }
    }

    func summary(now: Date) -> String {
        guard bike == .live, let speedKmh, let rpm else {
            return "\(statusText), speed not available, \(fuel.spoken(now: now))"
        }
        let gearName: String? = switch gear {
        case .neutral: "neutral"
        case .engaged(let number): "gear \(number)"
        case nil: nil
        }
        return [
            "\(speedKmh) kilometres per hour",
            gearName,
            "\(rpm.formatted()) RPM",
            ridingMode?.title.map { "riding mode \($0)" },
            fuel.spoken(now: now),
        ].compactMap { $0 }.joined(separator: ", ")
    }
}

extension RideDashboardContent {
    init(
        ride: RideRecordingService.ActiveRide?,
        status: BikeStatus,
        connection: BikeConnectionManagerState?,
        lastKnown: LastKnownBike?,
        guidance: GuidanceState?,
        destinationName: String?,
        isNavigating: Bool,
        isArrivalShown: Bool,
        now: Date
    ) {
        let bike = Self.bikeState(status, connection: connection)
        let telemetry = bike == .live ? status.telemetry : nil
        let showsNavigation = isNavigating && (guidance?.status != .arrived || isArrivalShown)
        rideTitle = ride?.kind == .sortie ? "Sortie" : "Ride detected"
        if showsNavigation, let destinationName {
            rideDetail = "Navigating to \(destinationName)"
        } else if let startedAt = ride?.startedAt {
            rideDetail = "Recording since \(startedAt.formatted(date: .omitted, time: .shortened))"
        } else {
            rideDetail = "Recording"
        }
        startedAt = ride?.startedAt ?? now
        distanceMetres = ride?.distanceMetres ?? 0
        self.bike = bike
        speedKmh = telemetry?.speedKmh
        rpm = telemetry?.rpm
        gear = telemetry?.gear
        ridingMode = telemetry?.ridingMode
        fuel = Self.fuel(bike, telemetry: telemetry, lastKnown: lastKnown)
        turn = showsNavigation ? Self.turn(guidance) : nil
        heartRate = nil
    }

    static func bikeState(_ status: BikeStatus, connection: BikeConnectionManagerState?) -> BikeState {
        switch connection {
        case nil, .demoData, .live:
            switch status.connection {
            case .connected: status.telemetry == nil ? .noData : .live
            case .connecting: .connecting
            case .disconnected: .disconnected
            }
        case .startingStream, .connectedNoData:
            .noData
        case .linking, .discovering, .enablingNotify:
            .connecting
        case .bikeOff(_, _, let isIgnitionOff):
            isIgnitionOff ? .bikeOff : .disconnected
        case .unpaired, .automaticOff, .bluetoothOff, .bluetoothUnauthorized, .bluetoothUnavailable, .waitingForBike, .failed, .pausedByOwner:
            .disconnected
        }
    }

    private static func fuel(_ bike: BikeState, telemetry: BikeTelemetry?, lastKnown: LastKnownBike?) -> FuelReading {
        switch bike {
        case .live:
            FuelReading(bars: telemetry?.fuelBars, readAt: telemetry?.fuelReadAt, source: .live)
        case .noData:
            FuelReading(bars: nil, readAt: nil, source: .live)
        case .connecting, .disconnected, .bikeOff:
            FuelReading(bars: lastKnown?.fuelBars, readAt: lastKnown?.fuelReadAt, source: .lastKnown)
        }
    }

    @MainActor
    static func turn(_ guidance: GuidanceState?) -> Turn {
        guard let guidance else { return .status(title: "Finding your position", arrival: nil) }
        let arrival = "Arrive \(GuidanceFormatting.arrivalTime(guidance.estimatedArrival)) · \(GuidanceFormatting.distance(guidance.remainingDistance)) left"
        switch guidance.status {
        case .arrived:
            return .arrived
        case .offRoute, .rerouting:
            return .status(title: guidance.status.title ?? "", arrival: arrival)
        case .rerouteFailed:
            return .status(title: guidance.status.title ?? "", arrival: nil)
        case .onRoute:
            guard let next = guidance.nextManeuver else { return .status(title: "Finding your position", arrival: arrival) }
            let distance = RideActivityFormatting.guidanceDistanceParts(next.distance)
            return .maneuver(
                symbol: next.maneuver.symbolName,
                value: distance.value,
                unit: distance.unit,
                street: GuidancePhrasing.title(for: next.maneuver),
                arrival: arrival,
                spoken: "\(GuidancePhrasing.approaching(next.maneuver, distance: next.distance)). \(arrival)"
            )
        }
    }
}
