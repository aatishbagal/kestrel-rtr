import RideActivity
import SwiftUI
import WidgetKit

// Invented places over open water.
private enum PreviewData {
    static let pier = WidgetSnapshot.Location(name: "Invented Pier, east gate", latitude: 0.5, longitude: -30.5)
    static let longName = WidgetSnapshot.Location(name: "Invented Harbour Promenade, northern gate", latitude: 0.5, longitude: -30.5)
    static let week = WidgetSnapshot.Week(start: WidgetSnapshot.Week.start(containing: .now), distance: 48_200, rideCount: 3)

    static let parked = WidgetSnapshot(parked: pier, fuelBars: 6, odometerKm: 12_480, week: week)
    static let oneBar = WidgetSnapshot(parked: pier, fuelBars: 1, odometerKm: 12_610, week: week)
    static let noFuel = WidgetSnapshot(parked: pier, week: week)
    static let sortie = WidgetSnapshot(parked: pier, fuelBars: 6, odometerKm: 12_482, recording: .sortie, week: week)
    static let ride = WidgetSnapshot(parked: pier, fuelBars: 6, odometerKm: 12_482, recording: .ride, week: week)
    static let noSpot = WidgetSnapshot(fuelBars: 6, odometerKm: 12_480)
    static let long = WidgetSnapshot(parked: longName, fuelBars: 8, odometerKm: 123_456, week: .init(start: week.start, distance: 1_248_200, rideCount: 24))
    static let all: [WidgetSnapshot?] = [parked, oneBar, noFuel, sortie, ride, noSpot, nil, long]

    static func home(_ style: WidgetStyleChoice, theme: Theme = .red) -> [HomeWidgetEntry] {
        all.enumerated().map { index, snapshot in
            HomeWidgetEntry(date: .now.addingTimeInterval(Double(index)), content: WidgetContent(snapshot), look: style.look(in: theme))
        }
    }

    static let lock = all.enumerated().map { index, snapshot in
        LockWidgetEntry(date: .now.addingTimeInterval(Double(index)), content: WidgetContent(snapshot))
    }
}

#Preview("2x2 Match app, Red", as: .systemSmall) { HomeWidget() } timeline: { for entry in PreviewData.home(.matchApp) { entry } }
#Preview("2x2 Match app, Slate", as: .systemSmall) { HomeWidget() } timeline: { for entry in PreviewData.home(.matchApp, theme: .slate) { entry } }
#Preview("2x2 Red glow, Slate theme", as: .systemSmall) { HomeWidget() } timeline: { for entry in PreviewData.home(.redGlow, theme: .slate) { entry } }
#Preview("2x2 Slate, Red theme", as: .systemSmall) { HomeWidget() } timeline: { for entry in PreviewData.home(.slate) { entry } }
#Preview("2x4 Match app, Red", as: .systemMedium) { HomeWidget() } timeline: { for entry in PreviewData.home(.matchApp) { entry } }
#Preview("2x4 Match app, Slate", as: .systemMedium) { HomeWidget() } timeline: { for entry in PreviewData.home(.matchApp, theme: .slate) { entry } }
#Preview("4x4 Match app, Red", as: .systemLarge) { HomeWidget() } timeline: { for entry in PreviewData.home(.matchApp) { entry } }
#Preview("4x4 Match app, Slate", as: .systemLarge) { HomeWidget() } timeline: { for entry in PreviewData.home(.matchApp, theme: .slate) { entry } }
#Preview("Lock, Parked", as: .accessoryRectangular) { ParkedLockWidget() } timeline: { for entry in PreviewData.lock { entry } }
#Preview("Lock, Sortie", as: .accessoryCircular) { SortieLockWidget() } timeline: { for entry in PreviewData.lock { entry } }
#Preview("Lock, Directions", as: .accessoryCircular) { DirectionsLockWidget() } timeline: { for entry in PreviewData.lock { entry } }
#Preview("Lock, inline", as: .accessoryInline) { InlineLockWidget() } timeline: { for entry in PreviewData.lock { entry } }
