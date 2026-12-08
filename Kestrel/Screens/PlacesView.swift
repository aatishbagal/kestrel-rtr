import BikeKit
import MapKit
import NavKit
import SwiftData
import SwiftUI

// The map layer of the Navigate tab: saved places, the destination and its route.
struct PlacesView: View {
    let places: ParkedLocationService
    @Binding var cameraPosition: MapCameraPosition
    var destination: NavigationDestination?
    var route: Route?
    let go: (Place) -> Void
    let chooseMapPoint: (GeoCoordinate) -> Void

    static let focusDistance: CLLocationDistance = 800
    static let minimumOverviewMetres: CLLocationDistance = 2000

    @Query(sort: [SortDescriptor(\Place.sortOrder), SortDescriptor(\Place.createdAt)]) private var allPlaces: [Place]

    @AppStorage(SettingsKeys.haptics) private var isHapticsEnabled = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var width: CGFloat = 370
    @State private var isListPresented = false
    @State private var droppedPinID: UUID?
    @State private var isLongPressing = false
    @State private var recognizedLongPresses = 0

    var body: some View {
        MapReader { proxy in
            Map(position: $cameraPosition) {
                UserAnnotation()
                ForEach(allPlaces) { place in
                    Marker(place.name, systemImage: place.mapSymbolName, coordinate: place.coordinate)
                        .tint(Color.bone)
                }
                if let route {
                    MapPolyline(coordinates: route.coordinates.map(\.locationCoordinate))
                        .stroke(Color.bone, lineWidth: 6)
                }
                if let destination, allPlaces.matching(destination) == nil {
                    Marker(destination.name, systemImage: "mappin", coordinate: destination.coordinate.locationCoordinate)
                        .tint(Color.bone)
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .mapControls {}
            .onAppear {
                if destination == nil {
                    showAllPlaces()
                }
            }
            .simultaneousGesture(dropPinGesture(proxy))
        }
        .safeAreaInset(edge: .bottom) {
            if destination == nil {
                placeCards
            }
        }
        .overlay(alignment: .topTrailing) {
            mapButtons
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width - 32 } action: { width = $0 }
        .sensoryFeedback(trigger: droppedPinID) { _, new in
            isHapticsEnabled && new != nil ? .impact(weight: .medium) : nil
        }
        .sensoryFeedback(trigger: recognizedLongPresses) { _, _ in
            isHapticsEnabled ? .impact(weight: .light) : nil
        }
        .sheet(isPresented: $isListPresented) {
            PlacesListSheet(places: places, pinned: allPlaces.pinned, droppedPinID: $droppedPinID) { place in
                isListPresented = false
                go(place)
            }
                .presentationDetents([.medium, .large])
        }
    }

    private var mapButtons: some View {
        GlassEffectContainer {
            VStack(spacing: BentoGrid.spacing) {
                mapButton("Show my location", systemImage: cameraPosition.followsUserLocation ? "location.fill" : "location") {
                    withAnimation(reduceMotion ? nil : .smooth) {
                        cameraPosition = .userLocation(fallback: cameraPosition)
                    }
                }
                mapButton("Pinned places", systemImage: "list.bullet") {
                    isListPresented = true
                }
            }
        }
        .padding(16)
    }

    private func mapButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.kestrelLabelEmphasized)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityLabel(title)
    }

    private var placeCards: some View {
        let grid = BentoGrid(width: width)
        let pinned = allPlaces.pinned
        return ScrollView(.horizontal) {
            HStack(spacing: BentoGrid.spacing) {
                parkedCard(allPlaces.parked)
                    .frame(width: grid.span(2), height: grid.unit)
                if pinned.isEmpty {
                    PlaceCard(systemImage: "mappin", title: "Pin places", detail: "Long-press the map to drop a pin") {
                        isListPresented = true
                    }
                    .frame(width: grid.span(2), height: grid.unit)
                } else {
                    ForEach(pinned) { place in
                        PlaceCard(systemImage: place.symbolName, title: place.name) {
                            focus(on: place)
                        } action: {
                            Button {
                                go(place)
                            } label: {
                                Chip {
                                    Text("Go")
                                        .font(.kestrelLabelEmphasized)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Go to \(place.name)")
                            .accessibilityHint("Shows the route")
                        }
                        .frame(width: grid.unit, height: grid.unit)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollIndicators(.hidden)
        .padding(.bottom, BentoGrid.spacing)
    }

    @ViewBuilder
    private func parkedCard(_ parked: Place?) -> some View {
        if let parked {
            TimelineView(.everyMinute) { context in
                PlaceCard(
                    systemImage: "motorcycle",
                    title: parked.name,
                    detail: "Parked · \(parked.elapsedText(now: context.date).map { "\($0) ago" } ?? "just now")",
                    glow: .leading
                ) {
                    focus(on: parked)
                } action: {
                    Button {
                        parked.openWalkingDirections()
                    } label: {
                        Chip {
                            Label("Walk", systemImage: "figure.walk")
                                .font(.kestrelLabelEmphasized)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Walking directions to your bike")
                    .accessibilityHint("Opens Maps")
                }
            }
        } else {
            PlaceCard(systemImage: "motorcycle", title: "No parked spot yet", detail: "Saved when your bike disconnects") {}
        }
    }

    private func showAllPlaces() {
        let latitudes = allPlaces.map(\.latitude)
        let longitudes = allPlaces.map(\.longitude)
        guard let south = latitudes.min(), let north = latitudes.max(),
              let west = longitudes.min(), let east = longitudes.max()
        else { return }
        let center = CLLocationCoordinate2D(latitude: (south + north) / 2, longitude: (west + east) / 2)
        let minimum = MKCoordinateRegion(center: center, latitudinalMeters: Self.minimumOverviewMetres, longitudinalMeters: Self.minimumOverviewMetres).span
        let span = MKCoordinateSpan(
            latitudeDelta: max((north - south) * 1.4, minimum.latitudeDelta),
            longitudeDelta: max((east - west) * 1.4, minimum.longitudeDelta)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }

    private func focus(on place: Place) {
        withAnimation(reduceMotion ? nil : .smooth) {
            cameraPosition = .camera(MapCamera(centerCoordinate: place.coordinate, distance: Self.focusDistance))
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
                chooseMapPoint(GeoCoordinate(coordinate))
            }
    }
}

private struct PlaceCard<Action: View>: View {
    let systemImage: String
    let title: String
    var detail: String?
    var glow: UnitPoint?
    let select: () -> Void
    @ViewBuilder let action: Action

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                action
            }
            Spacer(minLength: 4)
            Text(title)
                .font(.kestrelLabelEmphasized)
                .lineLimit(2)
            if let detail {
                Text(detail)
                    .font(.kestrelCaption)
                    .foregroundStyle(Color.boneSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .kestrelBox(glow: glow, padding: 14)
        .contentShape(RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous))
        .onTapGesture(perform: select)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Show on map", select)
    }
}

extension PlaceCard where Action == EmptyView {
    init(systemImage: String, title: String, detail: String? = nil, select: @escaping () -> Void) {
        self.init(systemImage: systemImage, title: title, detail: detail, select: select) { EmptyView() }
    }
}

private struct PlacesListSheet: View {
    let places: ParkedLocationService
    let pinned: [Place]
    @Binding var droppedPinID: UUID?
    let go: (Place) -> Void

    @Environment(\.modelContext) private var modelContext

    @State private var isPinning = false
    @State private var placeBeingRenamed: Place?
    @State private var newName = ""
    @State private var isLocationUnavailable = false

    var body: some View {
        List {
            Text("Pinned")
                .font(.kestrelDetailTitle)
                .textCase(.uppercase)
                .foregroundStyle(Color.bone)
                .accessibilityAddTraits(.isHeader)
                .kestrelListRow(top: 20)
            if pinned.isEmpty {
                ContentUnavailableView(
                    "No pinned places",
                    systemImage: "mappin",
                    description: Text("Pin where you are, or long-press the map and pin the point from its route.")
                )
                .foregroundStyle(Color.bone, Color.boneSecondary)
                .kestrelListRow()
            } else {
                ForEach(pinned) { place in
                    PlaceRow(place: place) { go(place) }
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
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            pinButton
                .padding(16)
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
    @Previewable @State var cameraPosition = MapCameraPosition.userLocation(fallback: .automatic)
    PlacesView(
        places: ParkedLocationService(
            bikeService: MockBikeService(status: .disconnected),
            locationProvider: CoreLocationProvider(),
            geocoder: MapKitPlaceGeocoder(),
            modelContext: modelContext
        ),
        cameraPosition: $cameraPosition,
        go: { _ in },
        chooseMapPoint: { _ in }
    )
    .preferredColorScheme(.dark)
}

#Preview("Empty") {
    @Previewable @State var cameraPosition = MapCameraPosition.userLocation(fallback: .automatic)
    let container = try! ModelContainer.kestrelInMemory()
    PlacesView(
        places: ParkedLocationService(
            bikeService: MockBikeService(status: .disconnected),
            locationProvider: CoreLocationProvider(),
            geocoder: MapKitPlaceGeocoder(),
            modelContext: container.mainContext
        ),
        cameraPosition: $cameraPosition,
        go: { _ in },
        chooseMapPoint: { _ in }
    )
    .modelContainer(container)
    .preferredColorScheme(.dark)
}
