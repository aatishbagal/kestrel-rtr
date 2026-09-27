import SwiftUI

struct RidesView: View {
    @State private var rides: [MockRide]

    init(rides: [MockRide] = MockRide.samples) {
        _rides = State(initialValue: rides)
    }

    var body: some View {
        Group {
            if rides.isEmpty {
                VStack(spacing: 0) {
                    title
                        .padding(.horizontal, 16)
                    ContentUnavailableView(
                        "Your rides appear here",
                        systemImage: "road.lanes",
                        description: Text("Just ride; Kestrel records automatically.")
                    )
                    .foregroundStyle(Color.bone, Color.boneSecondary)
                }
            } else {
                List {
                    title
                        .kestrelListRow()
                    section(.sortie, title: "Sorties", subtitle: "Recorded manually")
                    section(.auto, title: "Auto-detected", subtitle: "Bike connected and moving")
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.background)
    }

    private var title: some View {
        Text("Rides")
            .font(.kestrelScreenTitle)
            .textCase(.uppercase)
            .foregroundStyle(Color.bone)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private var groupsByMonth: Bool {
        Set(rides.map(\.month)).count > 1
    }

    @ViewBuilder
    private func section(_ kind: MockRide.Kind, title: String, subtitle: String) -> some View {
        let kindRides = rides.filter { $0.kind == kind }.sorted { $0.date > $1.date }
        if !kindRides.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.kestrelDetailTitle)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.bone)
                Text(subtitle)
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .kestrelListRow(top: 20)

            ForEach(months(in: kindRides), id: \.self) { month in
                if groupsByMonth {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .font(.kestrelSecondaryLabel)
                        .foregroundStyle(Color.boneSecondary)
                        .accessibilityAddTraits(.isHeader)
                        .kestrelListRow(top: 8)
                }
                ForEach(kindRides.filter { $0.month == month }) { ride in
                    RideRow(ride: ride)
                        .kestrelListRow()
                        .swipeActions {
                            // Removes the row from the temporary in-memory mock list only; there is no stored ride yet.
                            Button(role: .destructive) {
                                withAnimation {
                                    rides.removeAll { $0.id == ride.id }
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            ShareLink(item: "\(ride.name) · \(ride.summary)") {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                        }
                }
            }
        }
    }

    private func months(in rides: [MockRide]) -> [Date] {
        var seen = Set<Date>()
        return rides.map(\.month).filter { seen.insert($0).inserted }
    }
}

private extension MockRide {
    var month: Date {
        Calendar.current.dateInterval(of: .month, for: date)?.start ?? date
    }
}

private extension View {
    func kestrelListRow(top: CGFloat = 5) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 16, bottom: 5, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

#Preview("Rides") {
    RidesView()
        .preferredColorScheme(.dark)
}

#Preview("Empty") {
    RidesView(rides: [])
        .preferredColorScheme(.dark)
}
