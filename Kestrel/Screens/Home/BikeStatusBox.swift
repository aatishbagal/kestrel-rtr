import BikeKit
import SwiftUI

// Home's top box: live values while the bike is connected, with the last values it reported standing in
// until each live value arrives; otherwise the last values it reported.
struct BikeStatusBox: View {
    struct Values: Equatable {
        var odometerKm: Double?
        var fuel: FuelReading
        var topSpeedKmh: Int?
        var averageSpeedKmh: Int?

        init(_ telemetry: BikeTelemetry?) {
            odometerKm = telemetry?.odometerKm
            fuel = FuelReading(bars: telemetry?.fuelBars, readAt: telemetry?.fuelReadAt, source: .live)
            topSpeedKmh = telemetry?.topSpeedKmh
            averageSpeedKmh = telemetry?.averageSpeedKmh
        }

        init(_ lastKnown: LastKnownBike?) {
            odometerKm = lastKnown?.odometerKm
            fuel = Self.fuel(lastKnown)
            topSpeedKmh = lastKnown?.topSpeedKmh
            averageSpeedKmh = lastKnown?.averageSpeedKmh
        }

        init(_ telemetry: BikeTelemetry?, standingIn lastKnown: LastKnownBike?) {
            odometerKm = telemetry?.odometerKm ?? lastKnown?.odometerKm
            fuel = telemetry?.fuelBars == nil ? Self.fuel(lastKnown) : FuelReading(bars: telemetry?.fuelBars, readAt: telemetry?.fuelReadAt, source: .live)
            topSpeedKmh = telemetry?.topSpeedKmh ?? lastKnown?.topSpeedKmh
            averageSpeedKmh = telemetry?.averageSpeedKmh ?? lastKnown?.averageSpeedKmh
        }

        init(status: BikeStatus, lastKnown: LastKnownBike?, connection: BikeConnectionManagerState?) {
            switch connection {
            case nil, .demoData:
                self = status.connection == .connected ? Values(status.telemetry) : Values(lastKnown)
            case .some(let state) where state.isConnected:
                self = Values(status.telemetry, standingIn: lastKnown)
            default:
                self = Values(lastKnown)
            }
        }

        // Values stored before the read time existed fall back to when the bike was last seen.
        private static func fuel(_ lastKnown: LastKnownBike?) -> FuelReading {
            FuelReading(bars: lastKnown?.fuelBars, readAt: lastKnown.map { $0.fuelReadAt ?? $0.seenAt }, source: .lastKnown)
        }
    }

    let status: BikeStatus
    let lastKnown: LastKnownBike?
    var connection: BikeConnectionManagerState?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            odometer
            Spacer(minLength: 12)
            HStack(alignment: .top, spacing: BentoGrid.spacing) {
                reading(Self.text(values.topSpeedKmh), title: "Top km/h", spoken: Self.speedSpoken("Bike's top speed", values.topSpeedKmh))
                reading(Self.text(values.averageSpeedKmh), title: "Ride avg km/h", spoken: Self.speedSpoken("Bike's average speed for the ride", values.averageSpeedKmh))
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .padding(.vertical, BentoGrid.spacing)
        .kestrelBox(glow: .bottom)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bike photo")
    }

    private var values: Values {
        Values(status: status, lastKnown: lastKnown, connection: connection)
    }

    private var odometer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Self.odometerText(values.odometerKm))
                    .font(.kestrelBoxNumber(size: 44))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                Text("km")
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            Text("Odometer")
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(values.odometerKm.map { "Odometer, \(Self.odometerText($0)) kilometres" } ?? "Odometer, unknown")
    }

    private func reading(_ value: String, title: String, spoken: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.kestrelTileNumber(size: 20))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            Text(title)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken)
    }

    static func text(_ value: Int?) -> String {
        value.map { $0.formatted() } ?? "—"
    }

    static func odometerText(_ km: Double?) -> String {
        km.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "—"
    }

    static func speedSpoken(_ title: String, _ kmh: Int?) -> String {
        kmh.map { "\(title), \($0) kilometres per hour" } ?? "\(title), unknown"
    }
}

#Preview {
    let full = BikeTelemetry(speedKmh: 42, rpm: 5200, gear: .engaged(3), odometerKm: 12_345.6, fuelBars: 5, fuelReadAt: .now, topSpeedKmh: 98, averageSpeedKmh: 41)
    let partial = BikeTelemetry(speedKmh: 0, rpm: 1400, gear: nil, odometerKm: 12_345.6)
    let parked = LastKnownBike(odometerKm: 12_340.2, fuelBars: 2, fuelReadAt: .now.addingTimeInterval(-9_000), topSpeedKmh: 104, averageSpeedKmh: 37, seenAt: .now.addingTimeInterval(-7_200))
    ScrollView {
        VStack(spacing: 12) {
            BikeStatusBox(status: BikeStatus(connection: .connected, telemetry: full), lastKnown: nil)
                .frame(height: 242)
            BikeStatusBox(status: BikeStatus(connection: .connected, telemetry: partial), lastKnown: nil)
                .frame(height: 242)
            BikeStatusBox(status: .disconnected, lastKnown: parked)
                .frame(height: 242)
            BikeStatusBox(status: .disconnected, lastKnown: nil)
                .frame(height: 242)
            BikeStatusBox(status: .disconnected, lastKnown: parked, connection: .bikeOff(since: .now.addingTimeInterval(-720), cause: "", isIgnitionOff: true))
                .frame(height: 242)
            BikeStatusBox(status: BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 0, gear: nil)), lastKnown: parked, connection: .startingStream)
                .frame(height: 242)
            BikeStatusBox(status: .disconnected, lastKnown: parked, connection: .failed(reason: "Discovery failed", step: .discovery))
                .frame(height: 242)
        }
        .padding(16)
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}
