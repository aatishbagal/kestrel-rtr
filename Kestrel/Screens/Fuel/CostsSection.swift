import FuelKit
import SwiftUI

// Money spent on fuel and service together, as stat tiles on the bento grid. Shown only when a record has a cost.
struct CostsSection: View {
    let summary: CostsSummary
    let grid: BentoGrid
    let currencyCode: String

    @ScaledMetric(relativeTo: .caption) private var textScale: CGFloat = 1

    private var tileHeight: CGFloat {
        grid.unit * max(textScale, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            HStack(spacing: BentoGrid.spacing) {
                StatBox(title: "Total spent", value: FuelText.money(summary.total, code: currencyCode), numberSize: 32)
                    .frame(width: grid.span(2))
                StatBox(title: "This year", value: FuelText.money(summary.thisYear, code: currencyCode), numberSize: 22)
                    .frame(width: grid.unit)
            }
            .frame(height: tileHeight)

            HStack(spacing: BentoGrid.spacing) {
                StatBox(title: "Cost per km, all costs", value: FuelText.money(summary.costPerKm, code: currencyCode), numberSize: 22)
                    .frame(width: grid.unit)
                VStack(spacing: BentoGrid.spacing) {
                    split("Fuel", amount: summary.fuelTotal, share: summary.fuelShare)
                    split("Service", amount: summary.serviceTotal, share: summary.serviceShare)
                }
                .frame(width: grid.span(2))
            }
            .frame(height: tileHeight)
        }
    }

    private func split(_ title: String, amount: Double, share: Double?) -> some View {
        CompactStatBox(title: "\(title), \(FuelText.share(share))") {
            Text(FuelText.money(amount, code: currencyCode))
        }
    }
}
