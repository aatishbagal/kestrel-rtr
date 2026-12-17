import FuelKit
import SwiftUI

struct FuelFillRow: View {
    let fill: FuelFillRecord
    let tank: FuelTank?
    let currencyCode: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(FuelText.date(fill.date))
                    .font(.kestrelLabel)
                Spacer(minLength: 8)
                Text(fill.isFullTank ? "Full tank" : "Partial")
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    litres
                    Spacer(minLength: 12)
                    cost
                }
                VStack(alignment: .leading, spacing: 4) {
                    litres
                    cost
                }
            }
            Text(detail)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
            if let economy {
                Text(economy)
                    .font(.kestrelSecondaryLabel)
            }
        }
        .multilineTextAlignment(.leading)
        .kestrelBox(cornerRadius: KestrelRadius.listRow)
        .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.listRow, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var litres: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(FuelText.litres(fill.litres))
                .font(.kestrelTileNumber(size: 20))
            Text("L")
                .font(.kestrelMeta)
                .foregroundStyle(Color.boneSecondary)
        }
    }

    private var cost: some View {
        Text(FuelText.money(fill.totalCost, code: currencyCode))
            .font(.kestrelTileNumber(size: 20))
    }

    private var detail: String {
        ["\(FuelText.distance(fill.odometerKm)) km", fill.brand]
            .compactMap(\.self)
            .joined(separator: " · ")
    }

    private var economy: String? {
        guard let tank else {
            return fill.missedPreviousFill ? "A fill-up before this one was not logged" : nil
        }
        let economy = "\(FuelText.economy(tank.kmPerLitre)) km/l"
        guard let speed = tank.averageRideSpeedKmh else { return economy }
        return "\(economy) · rides averaged \(Int(speed.rounded()).formatted()) km/h"
    }
}
