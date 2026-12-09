import NavKit
import SwiftUI

struct NavigateSearchList: View {
    let search: PlaceSearchModel
    let pinned: [Place]
    let recents: [NavigationDestination]
    let choosePlace: (Place) -> Void
    let chooseSuggestion: (PlaceSuggestion) -> Void
    let chooseRecent: (NavigationDestination) -> Void

    var body: some View {
        List {
            if search.trimmedQuery.isEmpty {
                savedAndRecent
            } else {
                suggestions
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background {
            Color.background
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var savedAndRecent: some View {
        if pinned.isEmpty, recents.isEmpty {
            ContentUnavailableView(
                "Search for a place",
                systemImage: "magnifyingglass",
                description: Text("Your pinned places and recent destinations show here.")
            )
            .foregroundStyle(Color.bone, Color.boneSecondary)
            .kestrelListRow(top: 20)
        }
        if !pinned.isEmpty {
            sectionTitle("Saved")
            ForEach(pinned) { place in
                PlaceRow(place: place) { choosePlace(place) }
                    .kestrelListRow()
            }
        }
        if !recents.isEmpty {
            sectionTitle("Recent")
            ForEach(recents, id: \.self) { destination in
                DestinationRow(systemImage: "clock", title: destination.name, subtitle: destination.address) {
                    chooseRecent(destination)
                }
                .kestrelListRow()
            }
        }
    }

    @ViewBuilder
    private var suggestions: some View {
        if case .failed(let error) = search.phase {
            ContentUnavailableView(
                error == .offline ? "You're offline" : "Search unavailable",
                systemImage: error == .offline ? "wifi.slash" : "exclamationmark.triangle",
                description: Text(error == .offline
                    ? "Search needs an internet connection. Saved places still work."
                    : "Kestrel couldn't search Apple Maps. Try again.")
            )
            .foregroundStyle(Color.bone, Color.boneSecondary)
            .kestrelListRow(top: 20)
        } else if search.suggestions.isEmpty, search.phase == .results {
            ContentUnavailableView.search(text: search.trimmedQuery)
                .foregroundStyle(Color.bone, Color.boneSecondary)
                .kestrelListRow(top: 20)
        } else if search.suggestions.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(Color.bone)
                Text("Searching")
                    .font(.kestrelSecondaryLabel)
                    .foregroundStyle(Color.boneSecondary)
            }
            .accessibilityElement(children: .combine)
            .kestrelListRow(top: 20)
        } else {
            ForEach(search.suggestions) { suggestion in
                DestinationRow(systemImage: "mappin", title: suggestion.title, subtitle: suggestion.subtitle) {
                    chooseSuggestion(suggestion)
                }
                .kestrelListRow()
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.kestrelDetailTitle)
            .textCase(.uppercase)
            .foregroundStyle(Color.bone)
            .accessibilityAddTraits(.isHeader)
            .kestrelListRow(top: 20)
    }
}

private struct DestinationRow: View {
    let systemImage: String
    let title: String
    let subtitle: String?
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.kestrelLabel)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.kestrelLabel)
                        .lineLimit(2)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.kestrelSecondaryLabel)
                            .foregroundStyle(Color.boneSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .kestrelBox(cornerRadius: KestrelRadius.listRow)
            .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.listRow, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the route")
    }
}
