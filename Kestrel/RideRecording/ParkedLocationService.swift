import BikeKit
import CoreLocation
import Foundation
import OSLog
import SwiftData

@MainActor
final class ParkedLocationService {
    // A new parked spot this close to the last one keeps its name instead of geocoding again.
    static let sameSpotMetres = 50.0

    private let bikeService: any BikeService
    private let locationProvider: any LocationProvider
    private let geocoder: any PlaceGeocoder
    private let modelContext: ModelContext
    private var parkingTask: Task<Void, Never>?
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kestrel", category: "Places")

    init(
        bikeService: any BikeService,
        locationProvider: any LocationProvider,
        geocoder: any PlaceGeocoder,
        modelContext: ModelContext
    ) {
        self.bikeService = bikeService
        self.locationProvider = locationProvider
        self.geocoder = geocoder
        self.modelContext = modelContext
    }

    // Saves the parked spot each time a connected bike disconnects, whether or not a ride was recording.
    func run() async {
        var previous = bikeService.status.connection
        for await status in bikeService.statusUpdates() {
            if previous == .connected, status.connection == .disconnected {
                parkingTask?.cancel()
                parkingTask = Task { await saveParkedLocation() }
            }
            previous = status.connection
        }
    }

    @discardableResult
    func saveParkedLocation(at date: Date = .now) async -> Place? {
        guard let fix = await locationProvider.currentLocation(), !Task.isCancelled else { return nil }
        let name: String
        if let current = try? Place.currentParked(in: modelContext), current.isWithin(Self.sameSpotMetres, ofLatitude: fix.latitude, longitude: fix.longitude) {
            name = current.name
        } else {
            name = await self.name(latitude: fix.latitude, longitude: fix.longitude)
        }
        guard !Task.isCancelled else { return nil }
        do {
            return try Place.setParked(name: name, latitude: fix.latitude, longitude: fix.longitude, at: date, in: modelContext)
        } catch {
            logger.error("Could not save the parked location: \(error.localizedDescription)")
            return nil
        }
    }

    // Without a name the place is named after its address.
    func pinCurrentLocation(named name: String? = nil) async -> Place? {
        guard let fix = await locationProvider.currentLocation() else { return nil }
        return await pin(latitude: fix.latitude, longitude: fix.longitude, named: name)
    }

    func pin(latitude: Double, longitude: Double, named givenName: String? = nil) async -> Place? {
        let name = if let givenName { givenName } else { await name(latitude: latitude, longitude: longitude) }
        do {
            return try Place.addPinned(name: name, latitude: latitude, longitude: longitude, in: modelContext)
        } catch {
            logger.error("Could not pin the place: \(error.localizedDescription)")
            return nil
        }
    }

    private func name(latitude: Double, longitude: Double) async -> String {
        await geocoder.placeName(latitude: latitude, longitude: longitude)
            ?? PlaceNaming.fallbackName(latitude: latitude, longitude: longitude)
    }
}

extension Place {
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func isWithin(_ metres: Double, ofLatitude otherLatitude: Double, longitude otherLongitude: Double) -> Bool {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: otherLatitude, longitude: otherLongitude)) <= metres
    }
}
