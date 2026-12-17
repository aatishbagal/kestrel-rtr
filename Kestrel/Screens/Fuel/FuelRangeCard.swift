import FuelKit
import SwiftUI

// The computed range, kept visibly apart from the bike's own reading: the dash bars sit under it only
// while the bike is live, with the gauge's own freshness caption.
struct FuelRangeCard: View {
    let estimate: FuelRangeEstimate?
    let hasFullFill: Bool
    let reserveLitres: Double?
    let liveFuel: FuelReading?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            computed
            if let liveFuel {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bike's own reading")
                        .font(.kestrelCaption)
                        .foregroundStyle(Color.boneSecondary)
                        .accessibilityHidden(true)
                    FuelGauge(reading: liveFuel, now: now)
                }
            }
        }
        .kestrelBox(glow: .top)
    }

    private var computed: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Estimated range")
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(estimate.map { $0.wholeKm.formatted() } ?? "—")
                    .font(.kestrelBoxNumber(size: 44))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                if estimate != nil {
                    Text("km")
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                }
            }
            if let estimate {
                Text(FuelText.rangeBasis(estimate))
                    .font(.kestrelSecondaryLabel)
                ForEach(notes(for: estimate), id: \.self) { note in
                    caption(note)
                }
            } else {
                Text(hasFullFill ? "Add a second full fill-up so Kestrel can work out your economy." : "Add a full-tank fill-up to start.")
                    .font(.kestrelSecondaryLabel)
            }
            caption("A computed estimate, not a bike reading. The fuel bars on the dash are the bike's own reading.")
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func notes(for estimate: FuelRangeEstimate) -> [String] {
        var notes: [String] = []
        if let reserveLitres, reserveLitres > 0 {
            notes.append("Stops \(FuelText.litres(reserveLitres)) L short, for your reserve.")
        }
        if estimate.uncountedTopUps > 0 {
            notes.append("Top-ups since that fill are not counted, so this reads low.")
        }
        return notes
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.kestrelCaption)
            .foregroundStyle(Color.boneSecondary)
    }
}
