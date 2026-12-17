import Foundation
import NavKit
import Observation
import RideActivity
import SwiftData

// Carries out what the widgets, controls and Siri ask for, through the same services as the app's own screens.
// Nothing here talks to the bike.
@Observable
final class WidgetActionHandler: WidgetActionHandling {
    enum Request: Equatable {
        case navigate(NavigationDestination)
        case places
        case locationProblem
    }

    // What the app should show next. RootTabView opens it and clears it.
    var request: Request?

    // Called before an action returns, because the system reads the snapshot again straight after it.
    @ObservationIgnored var onRecordingChanged: () -> Void = {}
    @ObservationIgnored private let rideRecording: RideRecordingService
    @ObservationIgnored private let places: ParkedLocationService
    @ObservationIgnored private let modelContext: ModelContext
    @ObservationIgnored private let isLocationDenied: () -> Bool
    @ObservationIgnored private let openWalking: (Place) -> Void

    init(
        rideRecording: RideRecordingService,
        places: ParkedLocationService,
        modelContext: ModelContext,
        isLocationDenied: @escaping () -> Bool,
        openWalking: @escaping (Place) -> Void = { $0.openWalkingDirections() }
    ) {
        self.rideRecording = rideRecording
        self.places = places
        self.modelContext = modelContext
        self.isLocationDenied = isLocationDenied
        self.openWalking = openWalking
    }

    func startSortie() throws(WidgetActionError) {
        // A ride that is recording already can always become a sortie.
        guard rideRecording.activeRide != nil || !isLocationDenied() else { throw .locationDenied }
        rideRecording.startOrConvertToSortie()
        onRecordingChanged()
    }

    func endRide() {
        rideRecording.endRideOutsideTheApp()
        onRecordingChanged()
    }

    func openWalkingDirections() {
        // The rider is on the bike.
        guard rideRecording.activeRide == nil else { return }
        guard let parked = try? Place.currentParked(in: modelContext) else {
            request = .places
            return
        }
        openWalking(parked)
    }

    func openNavigation(to placeID: UUID?) {
        let pinned = (try? Place.pinnedPlaces(in: modelContext)) ?? []
        request = pinned.first { $0.id == placeID }.map { .navigate($0.destination) } ?? .places
    }

    func pinCurrentLocation() async throws(WidgetActionError) -> String {
        guard !isLocationDenied() else { throw .locationDenied }
        guard let place = await places.pinCurrentLocation(named: NavigateView.droppedPinName) else { throw .locationUnavailable }
        return place.name
    }

    func showLocationProblem() {
        request = .locationProblem
    }

    func open(_ link: WidgetActionLink) {
        switch link {
        case .startSortie:
            do {
                try startSortie()
            } catch {
                showLocationProblem()
            }
        case .endSortie: endRide()
        case .walkToBike: openWalkingDirections()
        }
    }
}
