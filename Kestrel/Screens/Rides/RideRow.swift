import SwiftUI

struct RideRow: View {
    let ride: Ride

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

extension Ride {
    var summary: String {
        let day = startDate.formatted(.dateTime.day().month(.abbreviated))
        return "\(day) · \(summaryDistance) · \(summaryDuration)"
    }

    var summaryDistance: String {
        Measurement(value: distance, unit: UnitLength.meters)
            .converted(to: .kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    var summaryDuration: String {
        Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
    }
}

#if DEBUG
#Preview {
    let rides = PreviewSeedData.rides(relativeTo: .now)
    VStack(spacing: 10) {
        RideRow(ride: rides[0])
        RideRow(ride: rides[3])
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
#endif
