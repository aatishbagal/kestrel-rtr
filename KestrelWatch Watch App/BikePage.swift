import SwiftUI
import WatchLink

struct BikePage: View {
    let content: BikePageContent
    let rideStart: Date?

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(content.speed)
                    .font(.kestrelBoxNumber(size: 44))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(content.speedUnit)
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            if !isLuminanceReduced {
                HStack(spacing: 12) {
                    VStack(spacing: 2) {
                        Text("Gear")
                            .font(.kestrelCaption)
                            .foregroundStyle(Color.boneSecondary)
                        Text(content.gear)
                            .font(.kestrelTileNumber(size: 20))
                    }
                    Gauge(value: content.rpm ?? 0, in: 0...WatchPresentation.rpmGaugeMaximum) {
                        Text("RPM")
                    } currentValueLabel: {
                        Text(content.rpmText)
                            .minimumScaleFactor(0.5)
                    }
                    .gaugeStyle(.accessoryCircular)
                    .tint(Color.bone)
                }
                Text(content.connection)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                if let rideStart {
                    Text(timerInterval: rideStart...Date.distantFuture, countsDown: false)
                        .font(.kestrelMeta)
                        .monospacedDigit()
                        .foregroundStyle(Color.boneSecondary)
                }
            }
        }
        .foregroundStyle(Color.bone)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.accessibilityLabel)
    }
}

#Preview("Gear and RPM") {
    WatchPreview(sample: "riding", page: .bike)
}

#Preview("Gear unknown") {
    WatchPreview(sample: "ridingUnknownGear", page: .bike)
}

#Preview("Disconnected") {
    WatchPreview(sample: "disconnected", page: .bike)
}

#Preview("Always-On") {
    WatchPreview(sample: "riding", page: .bike)
        .environment(\.isLuminanceReduced, true)
}

#Preview("Largest text") {
    WatchPreview(sample: "riding", page: .bike)
        .dynamicTypeSize(.accessibility5)
}
