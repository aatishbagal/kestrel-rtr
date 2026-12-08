import BikeKit
import SwiftUI

struct RideView: View {
    let session: RideRecordingService

    @State private var width: CGFloat = 370
    @State private var isConfirmingEnd = false

    private var telemetry: BikeTelemetry? {
        session.status.telemetry
    }

    var body: some View {
        let grid = BentoGrid(width: width)

        VStack(spacing: BentoGrid.spacing) {
            header

            Speedometer(speedKmh: telemetry?.speedKmh, rpm: telemetry?.rpm)
                .frame(maxHeight: .infinity)
                .kestrelBox(glow: .bottomLeading, glowIntensity: glowIntensity)
                .animation(.smooth(duration: 0.6), value: glowIntensity)

            HStack(spacing: BentoGrid.spacing) {
                StatBox(title: "RPM", value: telemetry.map { String($0.rpm) } ?? "—")
                    .frame(width: grid.span(2), height: grid.unit)
                    .animation(.snappy, value: telemetry?.rpm)
                StatBox(title: "Gear", value: gearText)
                    .frame(width: grid.unit, height: grid.unit)
                    .animation(.snappy, value: gearText)
            }

            if !clusterTiles.isEmpty {
                HStack(spacing: BentoGrid.spacing) {
                    ForEach(clusterTiles) { tile in
                        CompactStatBox(title: tile.title) {
                            Text("\(Text(tile.value)) \(Text(tile.unit).font(.kestrelMeta).foregroundStyle(Color.boneSecondary))")
                                .contentTransition(.numericText())
                        }
                    }
                }
                .frame(height: grid.half)
                .animation(.smooth, value: clusterTiles.map(\.id))
            }

            HStack(spacing: BentoGrid.spacing) {
                // Navigation arrives in milestone 5; this is inert until then.
                Button {} label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 40, weight: .semibold))
                        Spacer(minLength: 4)
                        Text("Navigate")
                            .font(.kestrelLabelEmphasized)
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }
                .buttonStyle(.kestrelLightBox)
                .frame(width: grid.unit, height: grid.unit)

                VStack(spacing: BentoGrid.spacing) {
                    CompactStatBox(title: "Time") {
                        Text(session.activeRide?.startedAt ?? .now, style: .timer)
                    }
                    CompactStatBox(title: "Distance") {
                        Text(distanceText)
                            .contentTransition(.numericText())
                    }
                }
                .frame(width: grid.span(2), height: grid.unit)
            }

            if isConfirmingEnd {
                EndRideConfirmation(
                    isShort: session.isActiveRideShort,
                    distanceText: distanceText,
                    onSave: { session.endRide(saving: true) },
                    onDiscard: { session.endRide(saving: false) },
                    onCancel: { withAnimation(.smooth) { isConfirmingEnd = false } }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                SlideToConfirm(title: "Slide to end ride", systemImage: "stop.fill") {
                    withAnimation(.smooth) { isConfirmingEnd = true }
                }
                .transition(.opacity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(Color.background)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                session.isRideScreenPresented = false
            } label: {
                Image(systemName: "chevron.down")
                    .font(.kestrelLabelEmphasized)
                    .foregroundStyle(Color.bone)
                    .frame(width: 44, height: 44)
                    .background(Color.box, in: Circle())
            }
            .accessibilityLabel("Minimise ride")

            VStack(alignment: .leading, spacing: 0) {
                Text(rideTitle)
                    .font(.kestrelLabelEmphasized)
                    .foregroundStyle(Color.bone)
                Text(recordingSince)
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            Spacer()
            Text(session.status.connection == .connected ? "Connected" : "Disconnected")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(session.status.connection == .connected ? Color.bone : Color.boneSecondary)
        }
    }

    // Values the bike reports beyond speed, RPM and gear. A value the bike has not sent has no tile.
    // Top and average speed are left out: a second row would squeeze the speedometer on smaller phones.
    private var clusterTiles: [ClusterTile] {
        guard let telemetry else { return [] }
        return [
            // A count of cluster fuel bars; the number of bars in a full tank is unconfirmed.
            telemetry.fuelBars.map { ClusterTile(id: "fuel", title: "Fuel", value: $0.formatted(), unit: "bars") },
            telemetry.distanceToEmptyKm.map { ClusterTile(id: "range", title: "Range", value: $0.formatted(), unit: "km") },
            telemetry.odometerKm.map { ClusterTile(id: "odometer", title: "Odo", value: $0.formatted(.number.precision(.fractionLength(0))), unit: "km") },
        ].compactMap { $0 }
    }

    private var glowIntensity: Double {
        0.3 + 1.3 * min(Double(telemetry?.speedKmh ?? 0) / Speedometer.maxSpeedKmh, 1)
    }

    private var gearText: String {
        switch telemetry?.gear {
        case .neutral: "N"
        case .engaged(let number): String(number)
        case nil: "—"
        }
    }

    private var distanceText: String {
        session.activeRide?.formattedDistance ?? RideRecordingService.ActiveRide.formattedDistance(0)
    }

    private var rideTitle: String {
        session.activeRide?.kind == .sortie ? "Sortie" : "Ride detected"
    }

    private var recordingSince: String {
        guard let startedAt = session.activeRide?.startedAt else { return "Recording" }
        return "Recording since \(startedAt.formatted(date: .omitted, time: .shortened))"
    }
}

private struct ClusterTile: Identifiable {
    let id: String
    let title: String
    let value: String
    let unit: String
}

extension RideRecordingService.ActiveRide {
    var formattedDistance: String {
        Self.formattedDistance(distanceMetres)
    }

    static func formattedDistance(_ metres: Double) -> String {
        let measurement = Measurement(value: metres, unit: UnitLength.meters)
        if metres < 1000 {
            return measurement.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
        }
        return measurement.converted(to: .kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }
}
