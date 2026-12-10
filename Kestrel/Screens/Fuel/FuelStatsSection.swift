import Charts
import FuelKit
import SwiftUI

struct FuelStatsSection: View {
    let statistics: FuelStatistics
    let grid: BentoGrid
    let currencyCode: String
    var now: Date = .now

    // The tiles grow with the text size rather than cutting numbers off.
    @ScaledMetric(relativeTo: .caption) private var textScale: CGFloat = 1

    private var tileHeight: CGFloat {
        grid.unit * max(textScale, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            HStack(spacing: BentoGrid.spacing) {
                StatBox(title: "Overall economy", value: FuelText.economy(statistics.overallKmPerLitre), unit: "km/l")
                    .frame(width: grid.span(2))
                StatBox(title: "Last tank", value: FuelText.economy(statistics.lastTank?.kmPerLitre), unit: "km/l")
                    .frame(width: grid.unit)
            }
            .frame(height: tileHeight)

            HStack(spacing: BentoGrid.spacing) {
                StatBox(title: "Cost per km", value: FuelText.money(statistics.costPerKm, code: currencyCode), numberSize: 22)
                    .frame(width: grid.unit)
                StatBox(title: "Spent this month", value: FuelText.money(statistics.spend(inMonthOf: now), code: currencyCode), numberSize: 32)
                    .frame(width: grid.span(2))
            }
            .frame(height: tileHeight)

            HStack(spacing: BentoGrid.spacing) {
                StatBox(title: "Best tank", value: FuelText.economy(statistics.bestTank?.kmPerLitre), unit: "km/l", numberSize: 32)
                StatBox(title: "Worst tank", value: FuelText.economy(statistics.worstTank?.kmPerLitre), unit: "km/l", numberSize: 32)
            }
            .frame(height: tileHeight)

            if statistics.tanks.count >= 2 {
                FuelTrendChart(tanks: statistics.tanks)
            }
        }
    }
}

private struct FuelTrendChart: View {
    let tanks: [FuelTank]

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            Text("Economy per tank, km/l")
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
            Chart(tanks) { tank in
                LineMark(x: .value("Filled", tank.endDate), y: .value("km per litre", tank.kmPerLitre))
                    .foregroundStyle(Color.bone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Filled", tank.endDate), y: .value("km per litre", tank.kmPerLitre))
                    .foregroundStyle(Color.bone)
                    .accessibilityLabel(FuelText.date(tank.endDate))
                    .accessibilityValue("\(FuelText.economy(tank.kmPerLitre)) kilometres per litre")
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine()
                        .foregroundStyle(Color.boneSecondary.opacity(0.2))
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        .foregroundStyle(Color.boneSecondary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine()
                        .foregroundStyle(Color.boneSecondary.opacity(0.2))
                    AxisValueLabel()
                        .foregroundStyle(Color.boneSecondary)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 180)
        }
        .kestrelBox()
    }
}
