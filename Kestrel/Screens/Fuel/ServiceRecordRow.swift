import FuelKit
import SwiftUI

struct ServiceRecordRow: View {
    let record: ServiceLogRecord
    let currencyCode: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(FuelText.date(record.date))
                    .font(.kestrelLabel)
                Spacer(minLength: 8)
                Text(FuelText.money(record.totalCost, code: currencyCode))
                    .font(.kestrelTileNumber(size: 20))
            }
            Text(record.serviceNames.joined(separator: " · "))
                .font(.kestrelSecondaryLabel)
            Text("\(FuelText.distance(record.odometerKm)) km")
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
        }
        .multilineTextAlignment(.leading)
        .kestrelBox(cornerRadius: KestrelRadius.listRow)
        .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.listRow, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
