import BikeKit
import BikeProtocol
import SwiftUI

// Invented values for every state in the design, for previews only.
enum RideDashboardSample: String, CaseIterable {
    case live = "Live"
    case navigating = "Navigating"
    case redline = "Redline"
    case lowFuel = "Low fuel"
    case noData = "No data yet"
    case disconnected = "Disconnected"
    case disconnectedNavigating = "Disconnected, navigating"
    case rerouting = "Rerouting"
    case rerouteFailed = "Reroute failed"
    case arrived = "Arrived"
    case heartRate = "With heart rate"
    case longStreet = "Long street"

    func content(now: Date = .now) -> RideDashboardContent {
        let start = now.addingTimeInterval(-761)
        var content = RideDashboardContent(
            rideTitle: "Sortie",
            rideDetail: "Recording since \(start.formatted(date: .omitted, time: .shortened))",
            startedAt: start,
            distanceMetres: 5_200,
            bike: .live,
            speedKmh: 74,
            rpm: 6_400,
            gear: .engaged(3),
            ridingMode: .sport,
            fuel: FuelReading(bars: 6, readAt: now, source: .live)
        )
        switch self {
        case .live:
            break
        case .navigating:
            navigate(&content)
        case .redline:
            content.speedKmh = 118
            content.rpm = 10_400
            content.gear = .engaged(5)
            navigate(&content, symbol: "arrow.up", value: "2.4", unit: "km", street: "Old Mill Road")
        case .lowFuel:
            content.fuel = FuelReading(bars: 1, readAt: now.addingTimeInterval(-1_200), source: .live)
        case .noData:
            clearBike(&content, .noData)
            content.fuel = FuelReading(bars: nil, readAt: nil, source: .live)
        case .disconnected:
            clearBike(&content, .disconnected)
        case .disconnectedNavigating:
            clearBike(&content, .disconnected)
            navigate(&content)
        case .rerouting:
            navigate(&content)
            content.turn = .status(title: "Rerouting", arrival: "Arrive 9:23 · 8.1 km left")
        case .rerouteFailed:
            navigate(&content)
            content.turn = .status(title: "Reroute failed", arrival: nil)
        case .arrived:
            navigate(&content)
            content.turn = .arrived
        case .heartRate:
            content.heartRate = 112
        case .longStreet:
            content.speedKmh = 199
            content.distanceMetres = 123_400
            content.startedAt = now.addingTimeInterval(-4_361)
            navigate(&content, value: "120", unit: "km", street: "Riverside Avenue Service Lane towards the Old Mill Road Bridge")
            content.rideDetail = "Navigating to Riverside Avenue, east gate"
        }
        return content
    }

    private func navigate(_ content: inout RideDashboardContent, symbol: String = "arrow.turn.up.right", value: String = "300", unit: String = "m", street: String = "Riverside Avenue") {
        content.rideDetail = "Navigating to Home"
        content.turn = .maneuver(
            symbol: symbol,
            value: value,
            unit: unit,
            street: street,
            arrival: "Arrive 9:23 · 8.1 km left",
            spoken: "In \(value) \(unit), \(street). Arrive 9:23 · 8.1 km left"
        )
    }

    private func clearBike(_ content: inout RideDashboardContent, _ bike: RideDashboardContent.BikeState) {
        content.bike = bike
        content.speedKmh = nil
        content.rpm = nil
        content.gear = nil
        content.ridingMode = nil
        content.fuel = FuelReading(bars: 6, readAt: content.startedAt, source: .lastKnown)
    }
}

#if DEBUG
private struct DashboardPreview: View {
    let sample: RideDashboardSample
    var pace = DashboardPace(thermalState: .nominal, isLowPowerModeEnabled: false)
    var controls = DashboardControls()

    var body: some View {
        RideDashboardView(content: sample.content(), pace: pace, controls: controls)
            .preferredColorScheme(.dark)
    }
}

private extension DashboardControls {
    static var shown: DashboardControls {
        var controls = DashboardControls()
        controls.dashboardTapped(at: .now)
        return controls
    }

    static var confirming: DashboardControls {
        var controls = DashboardControls()
        controls.confirmEnd()
        return controls
    }
}

// Choose a small or a large iPhone in the canvas's device menu; every state is there in both rotations.
#Preview("Live, left", traits: .landscapeLeft) { DashboardPreview(sample: .live) }
#Preview("Live, right", traits: .landscapeRight) { DashboardPreview(sample: .live) }
#Preview("Navigating, left", traits: .landscapeLeft) { DashboardPreview(sample: .navigating) }
#Preview("Navigating, right", traits: .landscapeRight) { DashboardPreview(sample: .navigating) }
#Preview("Redline, left", traits: .landscapeLeft) { DashboardPreview(sample: .redline) }
#Preview("Redline, right", traits: .landscapeRight) { DashboardPreview(sample: .redline) }
#Preview("Low fuel, left", traits: .landscapeLeft) { DashboardPreview(sample: .lowFuel) }
#Preview("Low fuel, right", traits: .landscapeRight) { DashboardPreview(sample: .lowFuel) }
#Preview("No data, left", traits: .landscapeLeft) { DashboardPreview(sample: .noData) }
#Preview("No data, right", traits: .landscapeRight) { DashboardPreview(sample: .noData) }
#Preview("Disconnected, left", traits: .landscapeLeft) { DashboardPreview(sample: .disconnected) }
#Preview("Disconnected, right", traits: .landscapeRight) { DashboardPreview(sample: .disconnected) }
#Preview("Disconnected navigating, left", traits: .landscapeLeft) { DashboardPreview(sample: .disconnectedNavigating) }
#Preview("Disconnected navigating, right", traits: .landscapeRight) { DashboardPreview(sample: .disconnectedNavigating) }
#Preview("Rerouting, left", traits: .landscapeLeft) { DashboardPreview(sample: .rerouting) }
#Preview("Rerouting, right", traits: .landscapeRight) { DashboardPreview(sample: .rerouting) }
#Preview("Reroute failed, left", traits: .landscapeLeft) { DashboardPreview(sample: .rerouteFailed) }
#Preview("Reroute failed, right", traits: .landscapeRight) { DashboardPreview(sample: .rerouteFailed) }
#Preview("Arrived, left", traits: .landscapeLeft) { DashboardPreview(sample: .arrived) }
#Preview("Arrived, right", traits: .landscapeRight) { DashboardPreview(sample: .arrived) }
#Preview("Heart rate, left", traits: .landscapeLeft) { DashboardPreview(sample: .heartRate) }
#Preview("Heart rate, right", traits: .landscapeRight) { DashboardPreview(sample: .heartRate) }
#Preview("Long street, left", traits: .landscapeLeft) { DashboardPreview(sample: .longStreet) }
#Preview("Long street, right", traits: .landscapeRight) { DashboardPreview(sample: .longStreet) }
#Preview("Phone hot, left", traits: .landscapeLeft) { DashboardPreview(sample: .live, pace: DashboardPace(thermalState: .serious, isLowPowerModeEnabled: false)) }
#Preview("Phone hot, right", traits: .landscapeRight) { DashboardPreview(sample: .live, pace: DashboardPace(thermalState: .serious, isLowPowerModeEnabled: false)) }
#Preview("Controls, left", traits: .landscapeLeft) { DashboardPreview(sample: .live, controls: .shown) }
#Preview("Controls, right", traits: .landscapeRight) { DashboardPreview(sample: .live, controls: .shown) }
#Preview("End ride, left", traits: .landscapeLeft) { DashboardPreview(sample: .live, controls: .confirming) }
#Preview("End ride, right", traits: .landscapeRight) { DashboardPreview(sample: .live, controls: .confirming) }
#endif
