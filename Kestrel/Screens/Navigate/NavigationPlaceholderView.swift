import NavKit
import SwiftUI

// Stands in for the navigation screen until guidance arrives in 5.2 and 5.3.
struct NavigationPlaceholderView: View {
    let destination: NavigationDestination
    let route: Route
    let end: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            Text("Navigation")
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(destination.name)
                    .font(.kestrelLabelEmphasized)
                    .lineLimit(2)
                if let address = destination.address, !address.isEmpty {
                    Text(address)
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                        .lineLimit(2)
                }
            }
            .kestrelBox()
            .accessibilityElement(children: .combine)

            CompactStatBox(title: "Remaining distance") {
                Text(route.formattedDistance)
            }
            .fixedSize(horizontal: false, vertical: true)
            CompactStatBox(title: "Remaining time") {
                Text(route.formattedTravelTime)
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Button("End navigation", action: end)
                .buttonStyle(.kestrelLight)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.background)
    }
}

#Preview {
    let destination = NavigationDestination(name: "Sinhagad Fort", address: "Sinhagad Ghat Road, Pune", coordinate: GeoCoordinate(latitude: 18.3663, longitude: 73.7559))
    NavigationPlaceholderView(
        destination: destination,
        route: FakeRouteProvider.route(from: NavigationServices.fakeOrigin, to: destination.coordinate)
    ) {}
    .preferredColorScheme(.dark)
}
