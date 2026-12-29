import FuelKit
import SwiftUI

// Money spent on fuel, service and documents together, as stat tiles on the bento grid. Shown only when a record has a cost.
struct CostsSection: View {
    let summary: CostsSummary
    let grid: BentoGrid
    let currencyCode: String

    @ScaledMetric(relativeTo: .caption) private var textScale: CGFloat = 1

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var tileHeight: CGFloat {
        grid.unit * max(textScale, 1)
    }

    // Three across would cut off amounts in the accessibility text sizes, and unit-tall tiles would fill a
    // landscape screen, so both get boxes that are as tall as their text.
    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: BentoGrid.spacing) {
                totals
                categories
            }
        } else if verticalSizeClass == .compact {
            VStack(spacing: BentoGrid.spacing) {
                HStack(spacing: BentoGrid.spacing) { totals }
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: BentoGrid.spacing) { categories }
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            tiles
        }
    }

    @ViewBuilder
    private var totals: some View {
        StatBox(title: "Total spent", value: FuelText.money(summary.total, code: currencyCode), numberSize: 32)
        StatBox(title: "This year", value: FuelText.money(summary.thisYear, code: currencyCode), numberSize: 32)
        StatBox(title: "Cost per km, all costs", value: FuelText.money(summary.costPerKm, code: currencyCode), numberSize: 32)
    }

    @ViewBuilder
    private var categories: some View {
        StatBox(title: "Fuel, \(FuelText.share(summary.fuelShare))", value: FuelText.money(summary.fuelTotal, code: currencyCode), numberSize: 22)
        StatBox(title: "Service, \(FuelText.share(summary.serviceShare))", value: FuelText.money(summary.serviceTotal, code: currencyCode), numberSize: 22)
        if summary.documentsTotal > 0 {
            StatBox(title: "Documents, \(FuelText.share(summary.documentsShare))", value: FuelText.money(summary.documentsTotal, code: currencyCode), numberSize: 22)
        }
    }

    private var tiles: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            HStack(spacing: BentoGrid.spacing) {
                StatBox(title: "Total spent", value: FuelText.money(summary.total, code: currencyCode), numberSize: 32)
                    .frame(width: grid.span(2))
                StatBox(title: "This year", value: FuelText.roundedMoney(summary.thisYear, code: currencyCode), numberSize: 22)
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

            if summary.documentsTotal > 0 {
                split("Documents", amount: summary.documentsTotal, share: summary.documentsShare)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func split(_ title: String, amount: Double, share: Double?) -> some View {
        CompactStatBox(title: "\(title), \(FuelText.share(share))") {
            Text(FuelText.money(amount, code: currencyCode))
        }
    }
}
