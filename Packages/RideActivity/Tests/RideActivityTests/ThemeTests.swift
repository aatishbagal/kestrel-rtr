import Foundation
import Testing
@testable import RideActivity

@Suite("Theme")
struct ThemeTests {
    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "ThemeTests.\(UUID().uuidString)"))
    }

    @Test
    func theExtensionReadsWhatTheAppSavedAndRedOtherwise() throws {
        let shared = try defaults()
        #expect(SharedTheme.load(from: shared) == .red)
        #expect(SharedTheme.load(from: nil) == .red)
        SharedTheme.save(.slate, to: shared)
        #expect(SharedTheme.load(from: shared) == .slate)
        shared.set("addedLater", forKey: SharedTheme.key)
        #expect(SharedTheme.load(from: shared) == .red)
    }

    @Test
    func theExtensionReadsTheSavedTypefaceAndSFProOtherwise() throws {
        let shared = try defaults()
        #expect(SharedTypeface.load(from: shared) == .system)
        #expect(SharedTypeface.load(from: nil) == .system)
        SharedTypeface.save(.panchang, to: shared)
        #expect(SharedTypeface.load(from: shared) == .panchang)
        shared.set("addedLater", forKey: SharedTypeface.key)
        #expect(SharedTypeface.load(from: shared) == .system)
    }

    @Test
    func anUnknownThemeDecodesToRed() throws {
        let themes = try JSONDecoder().decode([Theme].self, from: Data(#"["slate", "red", "addedLater"]"#.utf8))
        #expect(themes == [.slate, .red, .red])
        #expect(Theme.red.toggled == .slate)
        #expect(Theme.slate.toggled == .red)
    }

    @Test(arguments: [
        (WidgetStyleChoice.matchApp, Theme.red, WidgetLook.redGlow),
        (.matchApp, .slate, .slate),
        (.redGlow, .red, .redGlow),
        (.redGlow, .slate, .redGlow),
        (.slate, .red, .slate),
        (.slate, .slate, .slate)
    ])
    func onlyMatchAppFollowsTheTheme(choice: WidgetStyleChoice, theme: Theme, look: WidgetLook) {
        #expect(choice.look(in: theme) == look)
    }

    @Test
    func aSnapshotFromBeforeTheThemeIsStillRead() throws {
        let old = Data(#"{"version":1,"fuelBars":6,"odometerKm":12480,"recording":"idle","pinned":[]}"#.utf8)
        let snapshot = try #require(WidgetSnapshotStore.decode(old))
        #expect(snapshot.theme == .red)
        #expect(snapshot.fuelBars == 6)
        #expect(snapshot.odometerKm == 12_480)
        #expect(snapshot.parked == nil)
    }

    @Test
    func theThemeIsKeptInTheFileAndReloadsOnlyTheHomeWidget() throws {
        let red = WidgetSnapshot(fuelBars: 6)
        let slate = WidgetSnapshot(fuelBars: 6, theme: .slate)
        #expect(try WidgetSnapshotStore.decode(WidgetSnapshotStore.encode(slate)) == slate)
        #expect(WidgetSurface.affected(from: red, to: slate) == [.home])
    }
}
