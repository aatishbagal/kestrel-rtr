import Foundation
import RideActivity

// What each Watch page shows for a state. Kept here, away from WatchKit, so every state can be tested.
public struct NavigationPageContent: Hashable, Sendable {
    public var arrowSymbol: String?
    public var distance: String?
    public var street: String?
    public var status: String?
    public var arrivalLine: String?
    public var accessibilityLabel: String
    public var canRepeat: Bool
}

public struct BikePageContent: Hashable, Sendable {
    public var speed: String
    public var speedUnit: String
    public var gear: String
    public var rpm: Double?
    public var rpmText: String
    public var connection: String
    public var accessibilityLabel: String
}

public struct IdlePageContent: Hashable, Sendable {
    public var title: String
    public var detail: String?
}

public enum WatchPresentation {
    public static let noRoute = "No route"
    public static let waitingTitle = "Waiting for a ride"
    public static let waitingDetail = "Kestrel starts here when a ride starts on your iPhone."
    public static let endedTitle = "Ride ended"
    public static let cuesNeedWorkout = "Turn cues need the workout permission. Allow it in the Health settings on your Watch."
    public static let rpmGaugeMaximum = 12_000.0
    public static let speedUnit = "km/h"

    public static func navigation(_ state: WatchState, locale: Locale = .current) -> NavigationPageContent {
        guard state.mode == .navigating, let navigation = state.navigation else {
            return NavigationPageContent(
                arrowSymbol: nil,
                distance: nil,
                street: nil,
                status: noRoute,
                arrivalLine: nil,
                accessibilityLabel: "\(noRoute).",
                canRepeat: false
            )
        }
        let status = statusTitle(navigation.status)
        let showsGuidance = navigation.status == .onRoute
        let arrow = navigation.status == .arrived ? RideActivityArrow.arrive : navigation.arrow
        let distance = RideActivityFormatting.guidanceDistance(navigation.distanceToManeuver, locale: locale)
        let arrivalLine = "Arrive \(RideActivityFormatting.arrivalTime(navigation.arrival, locale: locale)) · "
            + "\(RideActivityFormatting.guidanceDistance(navigation.remainingDistance, locale: locale)) left"
        let spoken: String
        if let status {
            spoken = "\(status)."
        } else if let instruction = navigation.instruction {
            spoken = "\(instruction)."
        } else {
            spoken = [distance, navigation.street].compactMap { $0 }.joined(separator: ", ") + "."
        }
        return NavigationPageContent(
            arrowSymbol: showsGuidance || navigation.status == .arrived ? arrow?.symbolName : nil,
            distance: showsGuidance ? distance : nil,
            street: showsGuidance ? navigation.street : nil,
            status: status,
            arrivalLine: navigation.status == .arrived ? nil : arrivalLine,
            accessibilityLabel: spoken,
            canRepeat: showsGuidance
        )
    }

    public static func bike(_ state: WatchState, locale: Locale = .current) -> BikePageContent {
        let isConnected = state.bike == .connected
        let speed = isConnected ? state.speedKmh : nil
        let rpm = isConnected ? state.rpm : nil
        let gear = isConnected ? state.gear : nil
        let speedText = speed.map { $0.formatted(.number.locale(locale)) } ?? RideActivityFormatting.unknown
        let gearText = gear.map { $0 == WatchState.neutralGear ? "N" : $0.formatted(.number.locale(locale)) } ?? RideActivityFormatting.unknown
        let rpmText = rpm.map { $0.formatted(.number.locale(locale)) } ?? RideActivityFormatting.unknown
        let connection = connectionText(state.bike)

        var sentences: [String] = []
        sentences.append(speed.map { "Speed \($0.formatted(.number.locale(locale))) kilometres per hour." } ?? "Speed unknown.")
        sentences.append(gear.map { $0 == WatchState.neutralGear ? "Neutral." : "Gear \($0.formatted(.number.locale(locale)))." } ?? "Gear unknown.")
        sentences.append(rpm.map { "\($0.formatted(.number.locale(locale))) RPM." } ?? "RPM unknown.")
        sentences.append("Bike \(connection.lowercased()).")

        return BikePageContent(
            speed: speedText,
            speedUnit: speedUnit,
            gear: gearText,
            rpm: rpm.map { min(Double($0), rpmGaugeMaximum) },
            rpmText: rpmText,
            connection: connection,
            accessibilityLabel: sentences.joined(separator: " ")
        )
    }

    public static func idle(_ state: WatchState) -> IdlePageContent {
        state.mode == .ended
            ? IdlePageContent(title: endedTitle, detail: waitingDetail)
            : IdlePageContent(title: waitingTitle, detail: waitingDetail)
    }

    public static func connectionText(_ link: WatchState.BikeLink) -> String {
        switch link {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .disconnected: "Disconnected"
        }
    }

    // Same wording as the Live Activity: nil while on route.
    public static func statusTitle(_ status: WatchState.RouteStatus) -> String? {
        RideActivityState.Navigation.Status(rawValue: status.rawValue)?.title
    }
}
