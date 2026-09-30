import BikeKit
import MapKit
import SwiftData
import SwiftUI

// Places sits in the Navigate tab until the Navigate search sheet it belongs in arrives in milestone 5.
struct PlacesView: View {
    let places: ParkedLocationService

    @Query(sort: [SortDescriptor(\Place.sortOrder), SortDescriptor(\Place.createdAt)]) private var allPlaces: [Place]

    @Environment(\.modelContext) private var modelContext

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @State private var width: CGFloat = 370
    @State private var cameraPosition = MapCameraPosition.automatic
    @State private var isPinning = false
    @State private var droppedPinID: UUID?
    @State private var isLongPressing = false
    @State private var recognizedLongPresses = 0
    @State private var placeBeingRenamed: Place?
    @State private var newName = ""
    @State private var isLocationUnavailable = false

    var body: some View {
        let pinned = allPlaces.pinned
        List {
            title
                .kestrelListRow()
            map
                .kestrelListRow()
            parkedBox(allPlaces.parked)
                .kestrelListRow()
            if pinned.isEmpty {
                ContentUnavailableView(
                    "No pinned places",
                    systemImage: "mappin",
                    description: Text("Pin where you are, or long-press the map to drop a pin.")
                )
                .foregroundStyle(Color.bone, Color.boneSecondary)
                .kestrelListRow()
            } else {
                ForEach(pinned) { place in
                    PlaceRow(place: place)
                        .kestrelListRow()
                        .swipeActions {
                            Button(role: .destructive) {
                                delete(place)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                newName = place.name
                                placeBeingRenamed = place
                            } label: {
                                Label("Rename", systemImage: "pencil")
                            }
                        }
                }
                .onMove { source, destination in
                    try? Place.movePinned(pinned, fromOffsets: source, toOffset: destination, in: modelContext)
                }
            }
            pinButton
                .kestrelListRow(top: 12)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.background)
        .onGeometryChange(for: CGFloat.self) { $0.size.width - 32 } action: { width = $0 }
        .sensoryFeedback(trigger: droppedPinID) { _, new in
            isHapticsEnabled && new != nil ? .impact(weight: .medium) : nil
        }
        .sensoryFeedback(trigger: recognizedLongPresses) { _, _ in
            isHapticsEnabled ? .impact(weight: .light) : nil
        }
        .alert("Rename place", isPresented: isRenaming, presenting: placeBeingRenamed) { place in
            TextField("Name", text: $newName)
            Button("Save") { rename(place) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Location unavailable", isPresented: $isLocationUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Kestrel couldn't find where you are. Check that location access is allowed in Settings, then try again.")
        }
    }

    private var title: some View {
        Text("Places")
            .font(.kestrelScreenTitle)
            .textCase(.uppercase)
            .foregroundStyle(Color.bone)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $cameraPosition) {
                UserAnnotation()
                ForEach(allPlaces) { place in
                    Marker(place.name, systemImage: place.mapSymbolName, coordinate: place.coordinate)
                        .tint(Color.bone)
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .simultaneousGesture(dropPinGesture(proxy))
        }
        .frame(height: BentoGrid(width: width).span(2))
        .clipShape(RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous))
    }

    @ViewBuilder
    private func parkedBox(_ parked: Place?) -> some View {
        if let parked {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    TimelineView(.everyMinute) { context in
                        Text("Parked · saved automatically · \(parked.elapsedText(now: context.date).map { "\($0) ago" } ?? "just now")")
                    }
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
                    Label(parked.name, systemImage: "motorcycle")
                        .font(.kestrelLabelEmphasized)
                }
                .accessibilityElement(children: .combine)
                Button {
                    parked.openWalkingDirections()
                } label: {
                    Label("Go", systemImage: "figure.walk")
                }
                .buttonStyle(.kestrelLight)
                .accessibilityLabel("Walking directions to your bike")
                .accessibilityHint("Opens Maps")
            }
            .kestrelBox(glow: .leading)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Label("No parked spot yet", systemImage: "motorcycle")
                    .font(.kestrelLabelEmphasized)
                Text("Saved automatically when your bike disconnects.")
                    .font(.kestrelMeta)
                    .foregroundStyle(Color.boneSecondary)
            }
            .accessibilityElement(children: .combine)
            .kestrelBox()
        }
    }

    private var pinButton: some View {
        Button {
            pinCurrentLocation()
        } label: {
            if isPinning {
                ProgressView()
                    .tint(Color.ink)
                    .accessibilityLabel("Pinning")
            } else {
                Label("Pin current location", systemImage: "mappin.and.ellipse")
            }
        }
        .buttonStyle(.kestrelLight)
        .disabled(isPinning)
    }

    private var isRenaming: Binding<Bool> {
        Binding {
            placeBeingRenamed != nil
        } set: { isPresented in
            if !isPresented {
                placeBeingRenamed = nil
            }
        }
    }

    private func dropPinGesture(_ proxy: MapProxy) -> some Gesture {
        LongPressGesture(minimumDuration: 0.5)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onChanged { value in
                if case .second(true, _) = value, !isLongPressing {
                    isLongPressing = true
                    recognizedLongPresses += 1
                }
            }
            .onEnded { value in
                isLongPressing = false
                guard case .second(true, let drag?) = value, let coordinate = proxy.convert(drag.location, from: .local) else { return }
                Task {
                    if let place = await places.pin(latitude: coordinate.latitude, longitude: coordinate.longitude) {
                        droppedPinID = place.id
                    }
                }
            }
    }

    private func pinCurrentLocation() {
        isPinning = true
        Task {
            if let place = await places.pinCurrentLocation() {
                droppedPinID = place.id
            } else {
                isLocationUnavailable = true
            }
            isPinning = false
        }
    }

    private func rename(_ place: Place) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        place.name = name
        try? modelContext.save()
    }

    private func delete(_ place: Place) {
        withAnimation {
            modelContext.delete(place)
            try? modelContext.save()
        }
    }
}

#Preview("Places", traits: .seededData) {
    @Previewable @Environment(\.modelContext) var modelContext
    PlacesView(places: ParkedLocationService(
        bikeService: MockBikeService(status: .disconnected),
        locationProvider: CoreLocationProvider(),
        geocoder: MapKitPlaceGeocoder(),
        modelContext: modelContext
    ))
    .preferredColorScheme(.dark)
}

#Preview("Empty") {
    let container = try! ModelContainer.kestrelInMemory()
    PlacesView(places: ParkedLocationService(
        bikeService: MockBikeService(status: .disconnected),
        locationProvider: CoreLocationProvider(),
        geocoder: MapKitPlaceGeocoder(),
        modelContext: container.mainContext
    ))
    .modelContainer(container)
    .preferredColorScheme(.dark)
}
