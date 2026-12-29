import BikeKit
import Foundation
import NavKit
import SwiftData

extension AppServices {
    // Demo mode's own settings, apart from the rider's. Emptied each time demo mode starts and ends.
    static let demoDefaultsName = "io.aatish.kestrel.demo"

    // How the app looks and feels carries over; everything else starts at its default.
    private static let carriedOverSettings = [SettingsKeys.appearance, SettingsKeys.colorTheme, SettingsKeys.displayTypeface, SettingsKeys.haptics]

    static func demo(copyingLookFrom rider: UserDefaults = .standard, defaultsName: String = demoDefaultsName) throws -> AppServices {
        let defaults = UserDefaults(suiteName: defaultsName) ?? UserDefaults()
        defaults.removePersistentDomain(forName: defaultsName)
        for key in carriedOverSettings {
            defaults.set(rider.object(forKey: key), forKey: key)
        }
        // Every screen reads the simulated bike's values under this source.
        defaults.set(BikeSource.mock.rawValue, forKey: SettingsKeys.bikeSource)

        let modelContainer = try DemoData.makeContainer()
        let modelContext = modelContainer.mainContext
        let mock = MockBikeService(
            behaviour: .onRequest(odometerKm: DemoData.odometerKm, fuelLitres: DemoData.fuelLitres),
            defaults: defaults
        )
        let bikeService = KestrelBikeService(
            mock: mock,
            real: BLEBikeService(
                transport: InertBikeTransport(),
                defaults: defaults,
                rememberedPeripheralKey: SettingsKeys.realBikePeripheral
            ),
            source: .mock
        )
        let locationProvider = DemoLocationProvider { [weak mock] in Double(mock?.status.telemetry?.speedKmh ?? 0) }
        let rideRecording = RideRecordingService(
            bikeService: bikeService,
            locationProvider: locationProvider,
            modelContext: modelContext,
            detectsRidesAutomatically: { defaults.object(forKey: SettingsKeys.detectsRidesAutomatically) as? Bool ?? true }
        )
        // The simulated bike rides while a sortie records and stands still otherwise.
        rideRecording.onRideEvent = { [weak mock] event in
            switch event {
            case .started: mock?.setRiding(true)
            case .ended: mock?.setRiding(false)
            }
        }
        let services = AppServices(
            modelContainer: modelContainer,
            defaults: defaults,
            bikeService: bikeService,
            lastKnownBike: LastKnownBikeStore(defaults: defaults),
            rideRecording: rideRecording,
            parkedLocation: ParkedLocationService(
                bikeService: bikeService,
                locationProvider: locationProvider,
                geocoder: DemoPlaceGeocoder(),
                modelContext: modelContext
            ),
            rideDeletion: RideDeletion(modelContext: modelContext),
            navigationSession: NavigationSession(),
            navigationServices: .demo(locationProvider: locationProvider, defaults: defaults),
            // No app group: the widgets keep the rider's own theme.
            theme: ThemeStore(defaults: defaults, shared: nil),
            outside: nil
        )
        services.onEnd = { defaults.removePersistentDomain(forName: defaultsName) }
        return services
    }
}
