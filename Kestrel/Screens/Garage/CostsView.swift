import FuelKit
import SwiftData
import SwiftUI

// The costs shown in the Fuel log, on a screen of their own.
struct CostsView: View {
    let isDemo: Bool

    @Query private var fills: [FuelFill]
    @Query private var serviceRecords: [ServiceRecord]
    @Query private var documents: [BikeDocument]

    @AppStorage(SettingsKeys.fuelCurrencyCode) private var currencyCode = FuelPreferences.defaultCurrencyCode

    @State private var width: CGFloat = 370

    var body: some View {
        let costs = CostsSummary(fills: fills.map(\.record), services: serviceRecords.map(\.record), documents: documents.map(\.record), now: .now)
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                GarageTitle(title: "Costs", isDemo: isDemo)
                if costs.hasData {
                    CostsSection(summary: costs, grid: BentoGrid(width: width), currencyCode: currencyCode)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No costs yet")
                            .font(.kestrelLabelEmphasized)
                        GarageLine("Enter a cost with a fill-up, a service or a document to see it here.")
                    }
                    .kestrelBox()
                    .accessibilityElement(children: .combine)
                }
            }
            // The boxes have fixed widths. With a minimum of zero this frame takes the screen's width instead of
            // theirs, so the boxes also get narrower again after a rotation.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
    }
}
