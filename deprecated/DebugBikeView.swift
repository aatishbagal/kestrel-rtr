import BikeKit
import SwiftUI

// Milestone 1 debug view proving the BikeService-to-UI wiring. Replace with the real Home screen in milestone 2.
struct DebugBikeView: View {
    let service: any BikeService

    @State private var status = BikeStatus.disconnected

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connection: \(connectionText)")
            Text("Speed: \(status.telemetry.map { "\($0.speedKmh) km/h" } ?? "—")")
            Text("RPM: \(status.telemetry.map { "\($0.rpm)" } ?? "—")")
            Text("Gear: \(status.telemetry.map { gearText($0.gear) } ?? "—")")
        }
        .monospacedDigit()
        .task {
            for await update in service.statusUpdates() {
                status = update
            }
        }
    }

    private var connectionText: String {
        switch status.connection {
        case .disconnected: "Disconnected"
        case .connecting: "Connecting"
        case .connected: "Connected"
        }
    }

    private func gearText(_ gear: BikeGear) -> String {
        switch gear {
        case .neutral: "N"
        case .engaged(let number): "\(number)"
        }
    }
}

#Preview {
    DebugBikeView(
        service: MockBikeService(
            status: BikeStatus(
                connection: .connected,
                telemetry: BikeTelemetry(speedKmh: 62, rpm: 5400, gear: .engaged(4))
            )
        )
    )
    .preferredColorScheme(.dark)
}
