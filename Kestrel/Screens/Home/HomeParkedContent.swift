import SwiftUI

struct HomeParkedContent: View {
    let openTab: (RootTabView.Destination) -> Void

    @State private var showsSortieNotice = false

    var body: some View {
        VStack(spacing: 12) {
            bikePhoto
            lifetime
            startSortie
            pinned
        }
    }

    // The repo's neutral placeholder until the bike photo flow exists.
    private var bikePhoto: some View {
        Image(systemName: "motorcycle")
            .font(.system(size: 96))
            .foregroundStyle(Color.bone)
            .frame(maxWidth: .infinity, minHeight: 200)
            .kestrelBox(glow: .bottom)
            .accessibilityLabel("Bike photo")
    }

    // Placeholder totals until ride storage lands in milestone 6.
    private var lifetime: some View {
        Button {
            openTab(.rides)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text("Lifetime")
                    .font(.kestrelLabelEmphasized)
                HStack(alignment: .top, spacing: 12) {
                    LifetimeStat(title: "Rides", value: "21", unit: nil)
                    LifetimeStat(title: "Distance", value: 194.5.formatted(.number.precision(.fractionLength(1))), unit: "km")
                    LifetimeStat(title: "Top", value: "74", unit: "km/h")
                }
            }
            .kestrelBox()
        }
        .buttonStyle(.plain)
    }

    // Sortie recording arrives with ride storage in milestone 6; the tap only explains that for now.
    private var startSortie: some View {
        Button {
            withAnimation(.snappy) {
                showsSortieNotice = true
            }
        } label: {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Start sortie")
                        .font(.kestrelDetailTitle)
                        .textCase(.uppercase)
                    Text(showsSortieNotice ? "Manual recording is not available yet." : "Record manually. Everyday rides are detected on their own.")
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.inkSecondary)
                        .contentTransition(.opacity)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.title2)
            }
        }
        .buttonStyle(.kestrelLightBox)
        .task(id: showsSortieNotice) {
            guard showsSortieNotice else { return }
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.snappy) {
                showsSortieNotice = false
            }
        }
    }

    // Placeholder chips until the Places data model lands in milestone 6.
    private var pinned: some View {
        Button {
            openTab(.places)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Text("Pinned")
                    .font(.kestrelLabelEmphasized)
                HStack(spacing: 10) {
                    Chip {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Parked · 2 hr")
                                .font(.kestrelCaption)
                                .foregroundStyle(Color.boneSecondary)
                            Text("Balaji Nagar")
                                .font(.kestrelSecondaryLabel)
                        }
                    }
                    Chip {
                        Text("Home")
                            .font(.kestrelSecondaryLabel)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    Chip {
                        Text("Work")
                            .font(.kestrelSecondaryLabel)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .kestrelBox()
        }
        .buttonStyle(.plain)
    }
}

private struct LifetimeStat: View {
    let title: String
    let value: String
    let unit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.kestrelBoxNumber(size: 22))
                if let unit {
                    Text(unit)
                        .font(.kestrelMeta)
                        .foregroundStyle(Color.boneSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
