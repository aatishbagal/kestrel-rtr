import BikeKit
import SwiftUI

struct HomeView: View {
    let service: any BikeService
    let openTab: (RootTabView.Destination) -> Void

    @State private var status = BikeStatus.disconnected

    private var ridingTelemetry: BikeTelemetry? {
        guard let telemetry = status.telemetry, telemetry.speedKmh > 0 else { return nil }
        return telemetry
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                header
                if let ridingTelemetry {
                    HomeRidingContent(telemetry: ridingTelemetry)
                        .transition(.opacity)
                } else {
                    HomeParkedContent(openTab: openTab)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .animation(.smooth, value: ridingTelemetry == nil)
        }
        .background(Color.background)
        .task {
            for await update in service.statusUpdates() {
                status = update
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("RTR 200 4V")
                .font(.kestrelScreenTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
            Spacer()
            Text(connectionText)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(status.connection == .connected ? Color.bone : Color.boneSecondary)
        }
    }

    private var connectionText: String {
        switch status.connection {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        }
    }
}

#Preview("Parked") {
    HomeView(service: MockBikeService(status: .disconnected)) { _ in }
        .preferredColorScheme(.dark)
}

#Preview("Connected, stationary") {
    HomeView(
        service: MockBikeService(
            status: BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 0, rpm: 1450, gear: .neutral))
        )
    ) { _ in }
    .preferredColorScheme(.dark)
}

#Preview("Riding") {
    HomeView(
        service: MockBikeService(
            status: BikeStatus(connection: .connected, telemetry: BikeTelemetry(speedKmh: 48, rpm: 5200, gear: .engaged(3)))
        )
    ) { _ in }
    .preferredColorScheme(.dark)
}

#Preview("Simulated") {
    let service = MockBikeService()
    HomeView(service: service) { _ in }
        .task { service.start() }
        .preferredColorScheme(.dark)
}
