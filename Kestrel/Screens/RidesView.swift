import SwiftData
import SwiftUI

struct RidesView: View {
    @Query(sort: \Ride.startDate, order: .reverse) private var rides: [Ride]

    @Environment(\.modelContext) private var modelContext

    var body: some View {
        List {
            title
                .kestrelListRow()
            section(.sortie, title: "Sorties", subtitle: "Recorded manually")
            section(.auto, title: "Auto-detected", subtitle: "Bike connected and moving")
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if rides.isEmpty {
                ContentUnavailableView(
                    "Your rides appear here",
                    systemImage: "road.lanes",
                    description: Text("Just ride; Kestrel records automatically.")
                )
                .foregroundStyle(Color.bone, Color.boneSecondary)
            }
        }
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
    private func section(_ kind: Ride.Kind, title: String, subtitle: String) -> some View {
        let kindRides = rides.filter { $0.kind == kind }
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
                            Button(role: .destructive) {
                                withAnimation {
                                    modelContext.delete(ride)
                                    try? modelContext.save()
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            // Share as image and GPX arrive with the ride detail screen.
                            ShareLink(item: "\(ride.name) · \(ride.summary)") {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                        }
                }
            }
        }
    }

    private func months(in rides: [Ride]) -> [Date] {
        var seen = Set<Date>()
        return rides.map(\.month).filter { seen.insert($0).inserted }
    }
}

private extension Ride {
    var month: Date {
        Calendar.current.dateInterval(of: .month, for: startDate)?.start ?? startDate
    }
}

private extension View {
    func kestrelListRow(top: CGFloat = 5) -> some View {
        listRowInsets(EdgeInsets(top: top, leading: 16, bottom: 5, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

#Preview("Rides", traits: .seededData) {
    RidesView()
        .preferredColorScheme(.dark)
}

#Preview("Empty") {
    RidesView()
        .modelContainer(for: Ride.self, inMemory: true)
        .preferredColorScheme(.dark)
}
