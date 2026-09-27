import BikeKit
import SwiftUI

struct HomeRidingContent: View {
    let telemetry: BikeTelemetry

    // UI-only stopwatch standing in for the ride clock until ride recording lands in milestone 6.
    @State private var startedAt = Date.now

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 12) {
            Text("Ride detected · recording since \(startedAt.formatted(date: .omitted, time: .shortened))")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            speed

            HStack(spacing: 12) {
                RidingTile(title: "Gear") {
                    liveNumber(gearText, value: gearValue)
                }
                RidingTile(title: "RPM") {
                    liveNumber(String(telemetry.rpm), value: telemetry.rpm)
                }
            }

            HStack(spacing: 12) {
                RidingTile(title: "Time") {
                    Text(startedAt, style: .timer)
                }
                // No distance source until ride recording lands in milestone 6.
                RidingTile(title: "Distance") {
                    Text("—")
                }
            }

            // Both inert for now: navigation arrives in milestone 5, ending a recorded ride in milestone 6.
            HStack(spacing: 12) {
                Button("Navigate") {}
                    .buttonStyle(.kestrelLight)
                Button("End ride") {}
                    .buttonStyle(.kestrelDark)
            }
        }
    }

    private var speed: some View {
        VStack(spacing: 0) {
            liveNumber(String(telemetry.speedKmh), value: telemetry.speedKmh)
                .font(.kestrelHeroNumber)
            Text("km/h")
                .font(.kestrelMeta)
                .foregroundStyle(Color.boneSecondary)
        }
        .frame(maxWidth: .infinity)
        .kestrelBox(glow: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed")
        .accessibilityValue("\(telemetry.speedKmh) kilometres per hour")
    }

    private func liveNumber(_ text: String, value: Int) -> some View {
        Text(text)
            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(value)))
            .animation(.snappy, value: value)
    }

    private var gearText: String {
        switch telemetry.gear {
        case .neutral: "N"
        case .engaged(let number): String(number)
        }
    }

    private var gearValue: Int {
        switch telemetry.gear {
        case .neutral: 0
        case .engaged(let number): number
        }
    }
}

private struct RidingTile<Value: View>: View {
    let title: String
    @ViewBuilder let value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
            value
                .font(.kestrelBoxNumber())
        }
        .kestrelBox(cornerRadius: KestrelRadius.tile, padding: 14)
        .accessibilityElement(children: .combine)
    }
}
