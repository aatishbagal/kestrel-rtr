import SwiftData
import SwiftUI

struct RidesView: View {
    @Query(sort: \Ride.startDate, order: .reverse) private var allRides: [Ride]

    @Environment(\.modelContext) private var modelContext
    @Environment(RideDeletion.self) private var deletion: RideDeletion?

    @Binding var openedRideID: UUID?

    @State private var path: [Ride] = []

    init(openedRideID: Binding<UUID?> = .constant(nil)) {
        _openedRideID = openedRideID
    }

    private var rides: [Ride] {
        allRides.excludingPendingDeletion(deletion)
    }

    var body: some View {
        NavigationStack(path: $path) {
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
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Ride.self) { ride in
                RideDetailView(ride: ride)
            }
        }
        .onChange(of: openedRideID, initial: true) { _, id in
            guard let id else { return }
            // A ride that no longer exists leaves the list on screen.
            path = rides.first { $0.id == id }.map { [$0] } ?? []
            openedRideID = nil
        }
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
                    Button {
                        path.append(ride)
                    } label: {
                        RideRow(ride: ride)
                    }
                    .buttonStyle(.plain)
                    .kestrelListRow()
                    .swipeActions {
                        Button(role: .destructive) {
                            withAnimation {
                                delete(ride)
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

    private func delete(_ ride: Ride) {
        if let deletion {
            deletion.delete(ride)
        } else {
            modelContext.delete(ride)
            try? modelContext.save()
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

#if DEBUG
#Preview("Rides", traits: .seededData) {
    RidesView()
        .preferredColorScheme(.dark)
}

#Preview("Empty") {
    RidesView()
        .modelContainer(for: Ride.self, inMemory: true)
        .preferredColorScheme(.dark)
}
#endif
