import AppIntents
import RideActivity
import SwiftUI
import WidgetKit

struct GoHomeConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Go Home"
    static let description = IntentDescription("Opens Kestrel with the route to a pinned place.")

    // Without a choice, the pinned place named Home.
    @Parameter(title: "Place")
    var place: PlaceEntity?
}

struct GoHomeControl: ControlWidget {
    struct Value {
        let content: WidgetControlContent
        let place: PlaceEntity?
    }

    struct Provider: AppIntentControlValueProvider {
        func previewValue(configuration: GoHomeConfiguration) -> Value {
            value(for: configuration, in: nil)
        }

        func currentValue(configuration: GoHomeConfiguration) async throws -> Value {
            value(for: configuration, in: WidgetSnapshotStore.shared.load())
        }

        private func value(for configuration: GoHomeConfiguration, in snapshot: WidgetSnapshot?) -> Value {
            let id = configuration.place?.id
            return Value(content: .goHome(snapshot, chosen: id), place: snapshot?.destination(chosen: id).map(PlaceEntity.init))
        }
    }

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: WidgetSurface.goHomeControl.kind, provider: Provider()) { value in
            ControlWidgetButton(action: StartNavigationIntent(place: value.place)) {
                ControlLabel(content: value.content, icon: Image(systemName: "house"))
            }
        }
        .displayName("Go Home")
        .description("Opens Kestrel with the route to a pinned place.")
    }
}

struct SortieControl: ControlWidget {
    struct Provider: ControlValueProvider {
        let previewValue = WidgetControlContent.sortie(nil)

        func currentValue() async throws -> WidgetControlContent {
            .sortie(WidgetSnapshotStore.shared.load())
        }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetSurface.sortieControl.kind, provider: Provider()) { content in
            ControlWidgetToggle(isOn: content.isOn, action: SetSortieRecordingIntent()) {
                Text(content.title)
            } valueLabel: { isOn in
                // While the tap is carried out, isOn is already the new state and content still the old one.
                Label {
                    Text((isOn == content.isOn ? content : .sortie(WidgetSnapshot(recording: isOn ? .sortie : .idle))).value ?? "")
                } icon: {
                    isOn ? Image(systemName: "stop.fill") : KestrelMarkSymbol.symbol
                }
                .controlWidgetActionHint(isOn ? "End recording" : "Start recording a sortie")
            }
            .tint(Color.bone)
        }
        .displayName("Sortie")
        .description("Starts and ends recording a sortie.")
    }
}

struct ParkedBikeControl: ControlWidget {
    struct Provider: ControlValueProvider {
        let previewValue = WidgetControlContent.parkedBike(nil)

        func currentValue() async throws -> WidgetControlContent {
            .parkedBike(WidgetSnapshotStore.shared.load())
        }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetSurface.parkedBikeControl.kind, provider: Provider()) { content in
            ControlWidgetButton(action: WalkToParkedBikeIntent()) {
                ControlLabel(content: content, icon: Image(systemName: "figure.walk"))
            }
        }
        .displayName("Parked bike")
        .description("Walking directions to your parked bike.")
    }
}

struct PinHereControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetSurface.pinHereControl.kind) {
            ControlWidgetButton(action: PinCurrentLocationIntent()) {
                ControlLabel(content: .pinHere, icon: Image(systemName: "mappin.and.ellipse"))
            }
        }
        .displayName("Pin here")
        .description("Saves where you are to your pinned places.")
    }
}

private struct ControlLabel: View {
    let content: WidgetControlContent
    let icon: Image

    var body: some View {
        Label {
            Text(content.title)
            if let value = content.value {
                Text(value)
            }
        } icon: {
            icon
        }
    }
}
