import SwiftUI

struct RideRow: View {
    let ride: MockRide

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                .font(.kestrelLabel)
            VStack(alignment: .leading, spacing: 2) {
                Text(ride.name)
                    .font(.kestrelLabel)
                Text(ride.summary)
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.kestrelMeta.weight(.semibold))
                .foregroundStyle(Color.boneTertiary)
                .accessibilityHidden(true)
        }
        .kestrelBox(glow: ride.kind == .sortie ? .leading : nil, cornerRadius: KestrelRadius.listRow)
        .accessibilityElement(children: .combine)
    }
}

extension MockRide {
    var summary: String {
        let day = date.formatted(.dateTime.day().month(.abbreviated))
        let kilometres = Measurement(value: distance, unit: UnitLength.meters)
            .converted(to: .kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
        let time = Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
        return "\(day) · \(kilometres) · \(time)"
    }
}

#Preview {
    VStack(spacing: 10) {
        RideRow(ride: MockRide.samples[0])
        RideRow(ride: MockRide.samples[3])
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
