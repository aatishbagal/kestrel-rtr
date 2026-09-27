import BikeKit
import SwiftUI

struct RideView: View {
    let session: RideSession

    @State private var width: CGFloat = 370
    @State private var isConfirmingEnd = false

    private var telemetry: BikeTelemetry? {
        session.status.telemetry
    }

    var body: some View {
        let grid = BentoGrid(width: width)

        VStack(spacing: BentoGrid.spacing) {
            header

            Speedometer(speedKmh: telemetry?.speedKmh)
                .frame(maxHeight: .infinity)
                .kestrelBox(glow: .bottomLeading, glowIntensity: glowIntensity)
                .animation(.smooth(duration: 0.6), value: glowIntensity)

            HStack(spacing: BentoGrid.spacing) {
                rpm
                    .frame(width: grid.span(2), height: grid.unit)
                StatBox(title: "Gear", value: gearText)
                    .frame(width: grid.unit, height: grid.unit)
                    .animation(.snappy, value: gearText)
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
                    // Both stand in until milestone 6 records rides: a UI-only stopwatch and speed-integrated distance.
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

            // Ends the on-screen ride only; nothing is recorded until milestone 6.
            SlideToConfirm(title: "Slide to end ride", systemImage: "stop.fill") {
                isConfirmingEnd = true
            }
            .confirmationDialog(endDialogTitle, isPresented: $isConfirmingEnd, titleVisibility: .visible) {
                if session.isActiveRideShort {
                    Button("Save anyway") { session.endRide() }
                    Button("Discard ride", role: .destructive) { session.endRide() }
                } else {
                    Button("End ride", role: .destructive) { session.endRide() }
                }
                Button("Keep riding", role: .cancel) {}
            } message: {
                if session.isActiveRideShort {
                    Text("This ride covered \(distanceText), under \(Int(RideSession.shortRideMetres)) m. Save it anyway or discard it?")
                }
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

    private var rpm: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(telemetry.map { String($0.rpm) } ?? "—")
                .font(.kestrelBoxNumber(size: 44))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText(value: Double(telemetry?.rpm ?? 0)))
            Spacer(minLength: 4)
            Gauge(value: Double(min(telemetry?.rpm ?? 0, Self.redlineRPM)), in: 0...Double(Self.redlineRPM)) {}
                .gaugeStyle(.accessoryLinearCapacity)
                .tint(Color.bone)
                .accessibilityHidden(true)
            Text("RPM")
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
                .padding(.top, 6)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .kestrelBox(padding: 14)
        .animation(.smooth(duration: 0.35), value: telemetry?.rpm)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RPM")
        .accessibilityValue(telemetry.map { String($0.rpm) } ?? "Unavailable")
    }

    private static let redlineRPM = 10_000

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

    private var endDialogTitle: String {
        session.isActiveRideShort ? "Short ride" : "End this ride?"
    }

    private var distanceText: String {
        session.activeRide?.formattedDistance ?? RideSession.ActiveRide.formattedDistance(0)
    }

    private var rideTitle: String {
        session.activeRide?.kind == .sortie ? "Sortie" : "Ride detected"
    }

    private var recordingSince: String {
        guard let startedAt = session.activeRide?.startedAt else { return "Recording" }
        return "Recording since \(startedAt.formatted(date: .omitted, time: .shortened))"
    }
}

extension RideSession.ActiveRide {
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
