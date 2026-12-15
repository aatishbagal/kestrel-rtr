import BikeKit
import BikeProtocol
import RideActivity
import SwiftUI

struct RideView: View {
    let session: RideRecordingService
    // Leaves the ride screen for the Navigate tab; the ride keeps recording.
    var openNavigate: () -> Void = {}

    @State private var width: CGFloat = 370
    @State private var isConfirmingEnd = false

    @Environment(\.isDemoMode) private var isDemoMode
    @Environment(BikeConnectionManager.self) private var connection: BikeConnectionManager?

    // The mode strip's height at the capped text size plus a small gap above it.
    @ScaledMetric(relativeTo: .caption) private var modeStripRoom: CGFloat = 28

    private var telemetry: BikeTelemetry? {
        session.status.telemetry
    }

    var body: some View {
        let grid = BentoGrid(width: width)

        VStack(spacing: BentoGrid.spacing) {
            header

            Speedometer(speedKmh: telemetry?.speedKmh, rpm: telemetry?.rpm)
                // Room for the mode strip on both sides keeps the speed and tachometer centred where they
                // were, and on short screens the speed shrinks rather than running under the strip.
                .padding(.vertical, ridingMode == nil ? 0 : modeStripRoom)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    RidingModeStrip(mode: ridingMode)
                }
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

            if fuel != nil || !clusterTiles.isEmpty {
                HStack(spacing: BentoGrid.spacing) {
                    if let fuel {
                        FuelGauge(reading: fuel)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                            .kestrelBox(padding: 14)
                    }
                    ForEach(clusterTiles) { tile in
                        CompactStatBox(title: tile.title) {
                            Text("\(Text(tile.value)) \(Text(tile.unit).font(.kestrelMeta).foregroundStyle(Color.boneSecondary))")
                                .contentTransition(.numericText())
                        }
                        .accessibilityLabel(tile.spoken)
                    }
                }
                .frame(minHeight: grid.half)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.smooth, value: clusterTiles.map(\.id))
            }

            HStack(spacing: BentoGrid.spacing) {
                Button {
                    openNavigate()
                } label: {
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
                .accessibilityHint("Opens Navigate. The ride keeps recording.")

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
                Text(rideTitle.labelledDemo(isDemoMode))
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
    private var fuel: FuelReading? {
        guard let telemetry, telemetry.fuelBars != nil else { return nil }
        return FuelReading(bars: telemetry.fuelBars, readAt: telemetry.fuelReadAt, source: .live)
    }

    private var clusterTiles: [ClusterTile] {
        guard let telemetry else { return [] }
        return [
            telemetry.odometerKm.map {
                ClusterTile(id: "odometer", title: "Odo", value: BikeStatusBox.odometerText($0), unit: "km", spoken: "Odometer, \(BikeStatusBox.odometerText($0)) kilometres")
            },
        ].compactMap { $0 }
    }

    private var ridingMode: RidingMode? {
        RidingModeStrip.mode(session.status, connection: connection?.state)
    }

    private var glowIntensity: Double {
        Speedometer.glowIntensity(speedKmh: telemetry?.speedKmh)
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
    let spoken: String
}

extension RideRecordingService.ActiveRide {
    var formattedDistance: String {
        Self.formattedDistance(distanceMetres)
    }

    static func formattedDistance(_ metres: Double) -> String {
        RideActivityFormatting.rideDistance(metres)
    }
}
