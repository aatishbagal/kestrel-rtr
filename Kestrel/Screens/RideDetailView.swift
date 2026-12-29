import OSLog
import RideActivity
import SwiftData
import SwiftUI

struct RideDetailView: View {
    // What the shared image shows that can change while the screen is open.
    private struct ShareContent: Equatable {
        let name: String
        let slateAmount: Double
        let typeface: DisplayTypeface
    }

    let ride: Ride

    @Environment(\.modelContext) private var modelContext
    @Environment(RideDeletion.self) private var deletion: RideDeletion?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @Environment(\.themeGlow) private var themeGlow

    @State private var width: CGFloat = 370
    @State private var samples: [RideSample] = []
    @State private var route: RideRoute?
    @State private var chartSeries: [RideChartSeries] = []
    @State private var shifts: [GearShift] = []
    @State private var isLoaded = false
    @State private var scrubbedSampleIndex: Int?
    @State private var shareImage: UIImage?
    @State private var gpxFile: URL?
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var isConfirmingDelete = false
    @State private var isDeleted = false

    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "RideDetail")

    var body: some View {
        let grid = BentoGrid(width: width)
        ScrollView {
            VStack(alignment: .leading, spacing: BentoGrid.spacing) {
                RideDetailHeader(ride: ride)
                routeBox
                    .frame(height: grid.span(2))
                RideStatsGrid(ride: ride, grid: grid)
                if !chartSeries.isEmpty {
                    RideChartView(samples: samples, series: chartSeries, scrubbedSampleIndex: $scrubbedSampleIndex)
                }
                if shifts.contains(where: \.isUpshift) {
                    GearShiftChartView(shifts: shifts)
                }
            }
            // Takes the screen's width rather than the boxes', which start out wider than a small phone.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                shareButton
            }
            ToolbarItem(placement: .topBarTrailing) {
                menu
            }
        }
        .task(id: ShareContent(name: ride.name, slateAmount: themeGlow.slateAmount, typeface: CurrentTypeface.shared.value)) {
            if !isLoaded {
                load()
            }
            exportGPX()
            shareImage = await RideShareImage.render(ride: ride, route: route, scale: displayScale, glow: themeGlow)
        }
        .alert("Rename ride", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Save", action: rename)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this ride?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete ride", role: .destructive) {
                isDeleted = true
                dismiss()
            }
        } message: {
            Text("The ride and its recorded track are removed from all your devices. You can undo this for a few seconds.")
        }
        // Deleting after the pop keeps the screen from reading a deleted ride while it animates away.
        .onDisappear {
            guard isDeleted else { return }
            if let deletion {
                deletion.delete(ride)
            } else {
                modelContext.delete(ride)
                try? modelContext.save()
            }
        }
    }

    @ViewBuilder
    private var routeBox: some View {
        if let route {
            RideRouteMap(route: route, highlighted: scrubbedSampleIndex.map(route.coordinate(nearestSample:)))
        } else {
            ContentUnavailableView(
                "No route",
                systemImage: "map",
                description: Text(isLoaded ? "No GPS positions were recorded on this ride." : "")
            )
            .foregroundStyle(Color.bone, Color.boneSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .kestrelBox()
        }
    }

    @ViewBuilder
    private var shareButton: some View {
        if let shareImage {
            ShareLink(
                item: Image(uiImage: shareImage),
                preview: SharePreview(ride.name, image: Image(uiImage: shareImage))
            ) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        } else {
            Button {} label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .disabled(true)
        }
    }

    private var menu: some View {
        Menu {
            Button {
                newName = ride.name
                isRenaming = true
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            if let shareImage {
                ShareLink(
                    item: Image(uiImage: shareImage),
                    preview: SharePreview(ride.name, image: Image(uiImage: shareImage))
                ) {
                    Label("Share as image", systemImage: "photo")
                }
            }
            Section("The export contains your route and ride data.") {
                if let gpxFile {
                    ShareLink(item: gpxFile, preview: SharePreview(gpxFile.lastPathComponent)) {
                        Label("Export GPX", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                }
                rideLogLink(.csv, title: "Export ride log (CSV)", systemImage: "tablecells")
                rideLogLink(.json, title: "Export ride log (JSON)", systemImage: "curlybraces")
            }
            Section {
                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
    }

    // The file is built off the main actor when the share sheet asks for it; the sheet shows its own
    // progress while it waits.
    private func rideLogLink(_ format: RideLogExport.Format, title: String, systemImage: String) -> some View {
        let export = RideLogExport(format: format, source: RideLogSource(ride: ride))
        return ShareLink(item: export, preview: SharePreview(export.fileName)) {
            Label(title, systemImage: systemImage)
        }
    }

    private func load() {
        if let data = ride.samples {
            do {
                samples = try RideSampleCodec.decompress(data)
            } catch {
                logger.error("Could not decode ride samples: \(error.localizedDescription)")
            }
        }
        route = RideRoute(samples: samples)
        chartSeries = RideChartSeries.available(in: samples, phoneMounted: ride.phoneMounted)
        shifts = GearShift.shifts(in: samples)
        isLoaded = true
    }

    private func exportGPX() {
        guard route != nil else { return }
        do {
            gpxFile = try GPXExporter.write(name: ride.name, rideID: ride.id, samples: samples)
        } catch {
            logger.error("Could not write GPX: \(error.localizedDescription)")
            gpxFile = nil
        }
    }

    private func rename() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        ride.name = name
        try? modelContext.save()
    }
}

struct RideDetailHeader: View {
    let ride: Ride

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ride.name)
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
            Text(subline)
                .font(.kestrelSecondaryLabel)
                .foregroundStyle(Color.boneSecondary)
        }
    }

    private var subline: String {
        let day = ride.startDate.formatted(.dateTime.day().month(.wide))
        let origin = ride.kind == .sortie ? "Recorded manually" : "Auto-detected"
        return "\(day) · \(origin)"
    }
}

#if DEBUG
#Preview("Sortie", traits: .seededData) {
    @Previewable @Query(sort: \Ride.startDate, order: .reverse) var rides: [Ride]
    NavigationStack {
        if let ride = rides.first(where: { $0.kind == .sortie && $0.samples != nil }) {
            RideDetailView(ride: ride)
        }
    }
    .preferredColorScheme(.dark)
}

#Preview("No samples", traits: .seededData) {
    @Previewable @Query(sort: \Ride.startDate, order: .reverse) var rides: [Ride]
    NavigationStack {
        if let ride = rides.first(where: { $0.samples == nil }) {
            RideDetailView(ride: ride)
        }
    }
    .preferredColorScheme(.dark)
}
#endif
