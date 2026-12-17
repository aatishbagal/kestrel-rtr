import BikeKit
import SwiftUI

// Fixed one-tap markers for the real bike's log and export, so that what the owner did lines up with the
// bytes. They are never sent to the bike and change nothing.
struct OwnerMarkersBlock: View {
    static let recentCount = 3

    let bike: BLEBikeService

    var body: some View {
        SettingsGroup("Markers") {
            OpeningSequenceNote(text: "Each tap adds a timestamped owner marker to the log and the export. Nothing is sent to the bike.")
            ForEach(OwnerMarker.allCases) { marker in
                ActionRow(marker.title) {
                    bike.mark(marker)
                }
                .accessibilityHint("Adds a timestamped marker to the log")
            }
            if !bike.markers.isEmpty {
                Text("Last markers")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
                    .padding(.top, 6)
                ForEach(bike.markers.suffix(Self.recentCount).reversed()) { entry in
                    SettingsRow(entry.marker.title) {
                        Text(entry.date, format: PacketLogRow.timeFormat)
                            .font(.kestrelMeta)
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
        }
    }
}
