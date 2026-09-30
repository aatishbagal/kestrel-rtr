import MapKit
import SwiftUI

struct PlaceRow: View {
    let place: Place

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: place.symbolName)
                .font(.kestrelLabel)
                .accessibilityHidden(true)
            Text(place.name)
                .font(.kestrelLabel)
                .lineLimit(2)
            Spacer(minLength: 8)
            // Starts turn-by-turn navigation once the navigation engine arrives in milestone 5.
            Button {} label: {
                Chip {
                    Text("Go")
                        .font(.kestrelLabelEmphasized)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Go to \(place.name)")
        }
        .kestrelBox(cornerRadius: KestrelRadius.listRow)
    }
}

extension Place {
    var symbolName: String {
        switch kind {
        case .parked:
            "motorcycle"
        case .pinned:
            switch name.lowercased() {
            case "home": "house.fill"
            case "work": "briefcase.fill"
            default: "mappin"
            }
        }
    }

    var mapSymbolName: String {
        kind == .parked ? "motorcycle" : "mappin"
    }

    // "2 hr", "5 min" or "3 days"; nil under a minute.
    func elapsedText(now: Date = .now) -> String? {
        let elapsed = now.timeIntervalSince(createdAt)
        guard elapsed >= 60 else { return nil }
        return Duration.seconds(elapsed).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 1))
    }

    func openWalkingDirections() {
        let item = MKMapItem(location: CLLocation(latitude: latitude, longitude: longitude), address: nil)
        item.name = name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}

extension Array where Element == Place {
    var parked: Place? {
        filter { $0.kind == .parked }.max { $0.createdAt < $1.createdAt }
    }

    var pinned: [Place] {
        filter { $0.kind == .pinned }
    }
}

#Preview {
    VStack(spacing: 10) {
        ForEach(PreviewSeedData.pinnedPlaces) { place in
            PlaceRow(place: place)
        }
        PlaceRow(place: Place(kind: .pinned, name: "Sinhagad Fort parking", latitude: 18.3663, longitude: 73.7559))
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(Color.background)
    .preferredColorScheme(.dark)
}
