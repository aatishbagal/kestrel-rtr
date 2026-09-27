import BikeKit
import SwiftUI

struct HomeView: View {
    let session: RideSession
    let openTab: (RootTabView.Destination) -> Void

    @State private var width: CGFloat = 370

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                header
                HomeParkedContent(
                    grid: BentoGrid(width: width),
                    canStartSortie: session.activeRide == nil,
                    startSortie: session.startSortie,
                    openTab: openTab
                )
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .animation(.smooth, value: session.activeRide == nil)
        }
        .background(Color.background)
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
                .foregroundStyle(session.status.connection == .connected ? Color.bone : Color.boneSecondary)
        }
    }

    private var connectionText: String {
        switch session.status.connection {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        }
    }
}

#Preview {
    let session = RideSession()
    HomeView(session: session) { _ in }
        .task { await session.observe(MockBikeService(status: .disconnected)) }
        .preferredColorScheme(.dark)
}
