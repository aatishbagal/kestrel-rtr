import AppIntents
import RideActivity
import SwiftUI
import WidgetKit

enum WidgetStyle: String, AppEnum {
    case matchApp
    case redGlow
    case slate

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
    static let caseDisplayRepresentations: [WidgetStyle: DisplayRepresentation] = [
        .matchApp: "Match app",
        .redGlow: "Red glow",
        .slate: "Slate"
    ]

    var choice: WidgetStyleChoice {
        switch self {
        case .matchApp: .matchApp
        case .redGlow: .redGlow
        case .slate: .slate
        }
    }
}

struct HomeWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Kestrel"
    static let description = IntentDescription("Where your bike is parked, its fuel and a sortie button.")

    @Parameter(title: "Style", default: .matchApp)
    var style: WidgetStyle
}

struct HomeWidgetEntry: TimelineEntry {
    let date: Date
    let content: WidgetContent
    var look = WidgetLook.redGlow
    var map: UIImage?
}

struct HomeWidgetProvider: AppIntentTimelineProvider {
    static let mapRetryInterval: TimeInterval = 30 * 60

    var store = WidgetSnapshotStore.shared

    func placeholder(in context: Context) -> HomeWidgetEntry {
        HomeWidgetEntry(date: .now, content: WidgetContent(nil), look: WidgetStyleChoice.matchApp.look(in: SharedTheme.load()))
    }

    func snapshot(for configuration: HomeWidgetConfiguration, in context: Context) async -> HomeWidgetEntry {
        await entry(for: configuration, in: context, at: .now)
    }

    // The app reloads the widget when its snapshot changes. On its own it only starts a new week, or tries again
    // after a map that could not be drawn.
    func timeline(for configuration: HomeWidgetConfiguration, in context: Context) async -> Timeline<HomeWidgetEntry> {
        let now = Date.now
        let entry = await entry(for: configuration, in: context, at: now)
        var next = WidgetSnapshot.Week.end(startingAt: WidgetSnapshot.Week.start(containing: now))
        if context.family == .systemLarge, entry.content.canWalkToBike, entry.map == nil {
            next = min(next, now.addingTimeInterval(Self.mapRetryInterval))
        }
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func entry(for configuration: HomeWidgetConfiguration, in context: Context, at now: Date) async -> HomeWidgetEntry {
        let snapshot = store.load()
        let content = WidgetContent(snapshot, at: now)
        var map: UIImage?
        if context.family == .systemLarge, content.canWalkToBike, let parked = snapshot?.parked {
            map = await ParkedMap(cache: store.map).image(of: parked, widgetWidth: context.displaySize.width, scale: context.environmentVariants.displayScale?.max() ?? 3)
        }
        let look = configuration.style.choice.look(in: snapshot?.theme ?? SharedTheme.load())
        return HomeWidgetEntry(date: now, content: content, look: look, map: map)
    }
}

struct HomeWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSurface.home.kind, intent: HomeWidgetConfiguration.self, provider: HomeWidgetProvider()) { entry in
            HomeWidgetView(entry: entry)
        }
        .configurationDisplayName("Kestrel")
        .description("Where your bike is parked, its fuel and a sortie button.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
