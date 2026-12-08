import BikeKit
import SwiftUI

// Home's top box: live values while the bike is connected, otherwise the last values it reported.
struct BikeStatusBox: View {
    struct Values: Equatable {
        var odometerKm: Double?
        // A count of the cluster's fuel bars. The number of bars in a full tank is unconfirmed, so it is
        // shown as bars, never as a percentage or litres.
        var fuelBars: Int?
        var distanceToEmptyKm: Int?
        var topSpeedKmh: Int?
        var averageSpeedKmh: Int?

        init(_ telemetry: BikeTelemetry?) {
            odometerKm = telemetry?.odometerKm
            fuelBars = telemetry?.fuelBars
            distanceToEmptyKm = telemetry?.distanceToEmptyKm
            topSpeedKmh = telemetry?.topSpeedKmh
            averageSpeedKmh = telemetry?.averageSpeedKmh
        }

        init(_ lastKnown: LastKnownBike?) {
            odometerKm = lastKnown?.odometerKm
            fuelBars = lastKnown?.fuelBars
            distanceToEmptyKm = lastKnown?.distanceToEmptyKm
            topSpeedKmh = lastKnown?.topSpeedKmh
            averageSpeedKmh = lastKnown?.averageSpeedKmh
        }
    }

    let status: BikeStatus
    let lastKnown: LastKnownBike?

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Self.connectionText(status.connection))
                        .font(.kestrelLabelEmphasized)
                        .foregroundStyle(isLive ? Color.bone : Color.boneSecondary)
                    Spacer(minLength: 8)
                    Text(detailText(now: context.date))
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                        .multilineTextAlignment(.trailing)
                }
                Spacer(minLength: 12)
                odometer
                Spacer(minLength: 12)
                HStack(alignment: .top, spacing: BentoGrid.spacing) {
                    reading(Self.text(values.fuelBars), title: "Fuel bars")
                    reading(Self.text(values.distanceToEmptyKm), title: "Range km")
                    reading(Self.text(values.topSpeedKmh), title: "Top km/h")
                    reading(Self.text(values.averageSpeedKmh), title: "Avg km/h")
                }
            }
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .kestrelBox(glow: .bottom)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Bike photo")
        }
    }

    private var isLive: Bool {
        status.connection == .connected
    }

    private var values: Values {
        isLive ? Values(status.telemetry) : Values(lastKnown)
    }

    private var odometer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(values.odometerKm.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—")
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
    }

    private func reading(_ value: String, title: String) -> some View {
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
    }

    private func detailText(now: Date) -> String {
        if isLive {
            return status.telemetry == nil ? "Waiting for data" : "Live"
        }
        guard let lastKnown, lastKnown.hasValues else { return "No bike data yet" }
        let age = lastKnown.age(at: now)
        guard age >= 60 else { return "Seen just now" }
        let elapsed = Duration.seconds(age).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 1))
        return "Seen \(elapsed) ago"
    }

    static func text(_ value: Int?) -> String {
        value.map { $0.formatted() } ?? "—"
    }

    static func connectionText(_ connection: BikeConnectionState) -> String {
        switch connection {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        }
    }
}

#Preview {
    let full = BikeTelemetry(speedKmh: 42, rpm: 5200, gear: .engaged(3), odometerKm: 12_345.6, fuelBars: 5, distanceToEmptyKm: 212, topSpeedKmh: 98, averageSpeedKmh: 41)
    let partial = BikeTelemetry(speedKmh: 0, rpm: 1400, gear: .neutral, odometerKm: 12_345.6)
    let parked = LastKnownBike(odometerKm: 12_340, fuelBars: 2, distanceToEmptyKm: 48, topSpeedKmh: 104, averageSpeedKmh: 37, seenAt: .now.addingTimeInterval(-7_200))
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
        }
        .padding(16)
    }
    .background(Color.background)
    .preferredColorScheme(.dark)
}
