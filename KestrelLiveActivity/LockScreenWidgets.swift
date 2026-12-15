import AppIntents
import RideActivity
import SwiftUI
import WidgetKit

struct LockWidgetEntry: TimelineEntry {
    let date: Date
    let content: WidgetContent
}

// The app reloads these when its snapshot changes; nothing in them changes with time.
struct LockWidgetProvider: TimelineProvider {
    var store = WidgetSnapshotStore.shared

    func placeholder(in context: Context) -> LockWidgetEntry {
        LockWidgetEntry(date: .now, content: WidgetContent(nil))
    }

    func getSnapshot(in context: Context, completion: @escaping (LockWidgetEntry) -> Void) {
        completion(LockWidgetEntry(date: .now, content: WidgetContent(store.load())))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LockWidgetEntry>) -> Void) {
        completion(Timeline(entries: [LockWidgetEntry(date: .now, content: WidgetContent(store.load()))], policy: .never))
    }
}

struct ParkedLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSurface.lockParked.kind, provider: LockWidgetProvider()) { entry in
            ParkedLockView(content: entry.content)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Parked")
        .description("Where your bike is parked, and its fuel.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct SortieLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSurface.lockSortie.kind, provider: LockWidgetProvider()) { entry in
            SortieLockView(content: entry.content)
                .widgetURL((entry.content.endsRecording ? WidgetActionLink.endSortie : .startSortie).url)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Sortie")
        .description("Starts or ends a sortie. The ring shows the fuel.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct DirectionsLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSurface.lockDirections.kind, provider: LockWidgetProvider()) { entry in
            DirectionsLockView(content: entry.content)
                .widgetURL(entry.content.canWalkToBike ? WidgetActionLink.walkToBike.url : nil)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Directions")
        .description("Walking directions to your parked bike.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct InlineLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSurface.lockInline.kind, provider: LockWidgetProvider()) { entry in
            // Next to the date on a narrow iPhone the place does not fit, and the fuel would be cut off.
            ViewThatFits {
                Label(entry.content.inline, systemImage: "motorcycle")
                Label("Fuel \(entry.content.fuelFraction)", systemImage: "motorcycle")
            }
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Kestrel")
        .description("Where your bike is parked, and its fuel.")
        .supportedFamilies([.accessoryInline])
    }
}

private struct ParkedLockView: View {
    static let gaugeWidth: CGFloat = 100

    let content: WidgetContent

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "motorcycle")
                Text(content.lead)
            }
            .font(.kestrelMeta.weight(.semibold))
            .foregroundStyle(.secondary)
            Text(content.lockScreenPlace)
                .font(.kestrelSecondaryLabel.weight(.semibold))
            // On a narrow phone the gauge gives way before the number does.
            HStack(spacing: 6) {
                Image(systemName: "fuelpump")
                    .font(.kestrelCaption)
                WidgetFuelGauge(bars: content.fuelBars, unlit: AnyShapeStyle(.tertiary), lit: AnyShapeStyle(.primary), gap: 2, height: 9)
                    .frame(maxWidth: Self.gaugeWidth)
                Text(content.fuelFraction)
                    .font(.kestrelCaption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.spokenSummary)
    }
}

private struct SortieLockView: View {
    static let markWidth: CGFloat = 30

    let content: WidgetContent

    var body: some View {
        if content.endsRecording {
            Button(intent: EndRideIntent(.finish)) {
                ring {
                    Image(systemName: "stop.fill")
                        .font(.title2)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End sortie")
        } else {
            Button(intent: StartSortieIntent()) {
                ring {
                    KestrelMarkSymbol.artwork
                        .resizable()
                        .scaledToFit()
                        .frame(width: Self.markWidth)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start sortie. \(content.spokenFuel)")
        }
    }

    private func ring(@ViewBuilder symbol: () -> some View) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            Gauge(value: Double(content.fuelBars ?? 0), in: 0...Double(WidgetSnapshot.fuelBarCount)) {
                EmptyView()
            } currentValueLabel: {
                symbol()
            }
            .gaugeStyle(.accessoryCircularCapacity)
        }
    }
}

private struct DirectionsLockView: View {
    let content: WidgetContent

    var body: some View {
        Button(intent: WalkToParkedBikeIntent()) {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: "figure.walk")
                        .font(.title2)
                    Text("Bike")
                        .font(.caption2.weight(.semibold))
                }
            }
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!content.canWalkToBike)
        .opacity(content.canWalkToBike ? 1 : 0.45)
        .accessibilityLabel("Walking directions to your bike")
        .accessibilityValue(content.isRecording ? "Unavailable while riding" : "")
    }
}
