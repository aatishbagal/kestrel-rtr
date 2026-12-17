import FuelKit
import SwiftData
import SwiftUI

// What Home's Range and Efficiency boxes say, from the Fuel log's own calculations.
nonisolated struct HomeFuelSummary: Equatable {
    static let unknown = "—"
    static let emptyCaption = "Add fill-ups in Garage"
    static let rangeCaption = "Estimate, not a bike reading"

    let range: String
    let efficiency: String
    let hasRange: Bool
    let hasEfficiency: Bool

    init(estimate: FuelRangeEstimate?, kmPerLitre: Double?) {
        range = estimate.map { $0.wholeKm.formatted() } ?? Self.unknown
        efficiency = FuelText.economy(kmPerLitre)
        hasRange = estimate != nil
        hasEfficiency = kmPerLitre != nil
    }

    var rangeNote: String {
        hasRange ? Self.rangeCaption : Self.emptyCaption
    }

    var efficiencyNote: String? {
        hasEfficiency ? nil : Self.emptyCaption
    }

    var spokenRange: String {
        "Range, \(hasRange ? "\(range) kilometres" : "not available"). \(rangeNote)."
    }

    var spokenEfficiency: String {
        hasEfficiency ? "Efficiency, \(efficiency) kilometres per litre." : "Efficiency, not available. \(Self.emptyCaption)."
    }
}

struct HomeFuelBoxes: View {
    let grid: BentoGrid
    let odometer: OdometerReading?
    let openFuelLog: () -> Void

    @Query private var fills: [FuelFill]
    @Query private var rides: [Ride]
    @Environment(RideDeletion.self) private var deletion: RideDeletion?
    @AppStorage(SettingsKeys.fuelTankCapacityLitres) private var tankCapacity = FuelPreferences.tankCapacityLitres
    @AppStorage(SettingsKeys.fuelReserveLitres) private var reserve: Double?

    // The boxes grow with the text size rather than cutting numbers off.
    @ScaledMetric(relativeTo: .caption) private var textScale: CGFloat = 1

    var body: some View {
        let summary = summary
        Button(action: openFuelLog) {
            HStack(spacing: BentoGrid.spacing) {
                StatBox(title: "Range", value: summary.range, unit: summary.hasRange ? "km" : nil, caption: summary.rangeNote)
                    .frame(width: grid.span(2))
                StatBox(title: "Efficiency", value: summary.efficiency, unit: summary.hasEfficiency ? "km/l" : nil, caption: summary.efficiencyNote)
                    .frame(width: grid.unit)
            }
            .frame(height: grid.unit * max(textScale, 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // One button to touch, but VoiceOver reads each box on its own.
        .accessibilityRepresentation {
            HStack {
                Button(summary.spokenRange, action: openFuelLog)
                Button(summary.spokenEfficiency, action: openFuelLog)
            }
            .accessibilityHint("Opens the fuel log in Garage")
        }
    }

    private var summary: HomeFuelSummary {
        let records = fills.map(\.record)
        return HomeFuelSummary(
            estimate: .estimate(
                fills: records,
                odometer: odometer,
                rides: rides.excludingPendingDeletion(deletion).map(\.fuelRide),
                tankCapacityLitres: tankCapacity,
                reserveLitres: reserve
            ),
            kmPerLitre: FuelStatistics(fills: records).overallKmPerLitre
        )
    }
}
