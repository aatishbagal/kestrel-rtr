import Foundation
import NavKit

// Every distance, time and sentence shown or spoken during navigation is built here.
enum GuidanceFormatting {
    static let kilometreThreshold = 1000.0
    static let wholeKilometreThreshold = 100_000.0
    static let shownMetreStep = 10.0
    static let spokenNearMetreStep = 10.0
    static let spokenFarMetreStep = 50.0
    static let spokenNearLimit = 100.0

    static func distance(_ metres: Double, locale: Locale = .current) -> String {
        let rounded = rounded(max(metres, 0), step: shownMetreStep)
        let style = Measurement<UnitLength>.FormatStyle.self
        if rounded < kilometreThreshold {
            return Measurement(value: rounded, unit: UnitLength.meters)
                .formatted(style.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
        }
        let kilometres = Measurement(value: rounded, unit: UnitLength.meters).converted(to: .kilometers)
        let digits = rounded < wholeKilometreThreshold ? 1 : 0
        return kilometres
            .formatted(style.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(digits))).locale(locale))
    }

    static func spokenDistance(_ metres: Double, locale: Locale = .current) -> String {
        let value = max(metres, 0)
        let step = value < spokenNearLimit ? spokenNearMetreStep : spokenFarMetreStep
        let rounded = rounded(value, step: step)
        if rounded < kilometreThreshold {
            let number = Int(rounded)
            return "\(number.formatted(.number.locale(locale))) \(number == 1 ? "metre" : "metres")"
        }
        let kilometres = rounded / 1000
        let digits = rounded < wholeKilometreThreshold ? 0...1 : 0...0
        let number = kilometres.formatted(.number.precision(.fractionLength(digits)).locale(locale))
        let isOne = (kilometres * 10).rounded() == 10
        return "\(number) \(isOne ? "kilometre" : "kilometres")"
    }

    static func remainingTime(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        Duration.seconds(roundedMinutes(seconds) * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, zeroValueUnits: .hide).locale(locale))
    }

    static func spokenTime(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        Duration.seconds(roundedMinutes(seconds) * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .wide, zeroValueUnits: .hide).locale(locale))
    }

    static func arrivalTime(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }

    static func roundedMinutes(_ seconds: TimeInterval) -> Double {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return max((seconds / 60).rounded(), 1)
    }

    private static func rounded(_ value: Double, step: Double) -> Double {
        (value / step).rounded() * step
    }
}

enum GuidancePhrasing {
    static let destination = "your destination"

    // Lowercase so it reads after "In 200 metres, ".
    static func action(for maneuver: Maneuver) -> String {
        if maneuver.isRoundabout, maneuver.type != .arrive {
            return "enter the roundabout"
        }
        return switch maneuver.type {
        case .depart: "set off"
        case .continue: "continue straight"
        case .slightRight: "bear right"
        case .right: "turn right"
        case .sharpRight: "turn sharp right"
        case .slightLeft: "bear left"
        case .left: "turn left"
        case .sharpLeft: "turn sharp left"
        case .uTurn: "make a U-turn"
        case .arrive: "arrive at \(destination)"
        }
    }

    static func instruction(for maneuver: Maneuver) -> String {
        if maneuver.isRoundabout, maneuver.type != .arrive, !maneuver.instruction.isEmpty {
            return lowercasingFirst(maneuver.instruction)
        }
        let action = action(for: maneuver)
        guard maneuver.type != .arrive, let street = streetName(of: maneuver) else { return action }
        return "\(action) onto \(street)"
    }

    static func title(for maneuver: Maneuver) -> String {
        if maneuver.type == .arrive {
            return "Destination"
        }
        return streetName(of: maneuver) ?? capitalizingFirst(action(for: maneuver))
    }

    static func approaching(_ maneuver: Maneuver, distance: Double, locale: Locale = .current) -> String {
        "In \(GuidanceFormatting.spokenDistance(distance, locale: locale)), \(instruction(for: maneuver))"
    }

    static func now(_ maneuver: Maneuver) -> String {
        capitalizingFirst(action(for: maneuver))
    }

    static let rerouting = "Rerouting"
    static let rerouted = "New route found"
    static let rerouteFailed = "Cannot find a route"
    static let arrived = "You have arrived"

    static func spokenLine(for event: GuidanceEvent.Kind, locale: Locale = .current) -> String? {
        switch event {
        case .approachingManeuver(let maneuver, _, let distance): approaching(maneuver, distance: distance, locale: locale)
        case .maneuverNow(let maneuver): now(maneuver)
        case .rerouting: rerouting
        case .rerouted: rerouted
        case .rerouteFailed: rerouteFailed
        case .arrived: arrived
        case .offRoute, .passedManeuver: nil
        }
    }

    static func bannerAccessibility(next: UpcomingManeuver, following: UpcomingManeuver?, locale: Locale = .current) -> String {
        var sentence = "\(approaching(next.maneuver, distance: next.distance, locale: locale))."
        if let following {
            sentence += " Then \(instruction(for: following.maneuver))."
        }
        return sentence
    }

    static func panelAccessibility(arrival: Date, remainingTime: TimeInterval, remainingDistance: Double, locale: Locale = .current) -> String {
        let time = GuidanceFormatting.spokenTime(remainingTime, locale: locale)
        let distance = GuidanceFormatting.spokenDistance(remainingDistance, locale: locale)
        let remaining = time.isEmpty ? distance : "\(time) and \(distance)"
        return "Arrival at \(GuidanceFormatting.arrivalTime(arrival, locale: locale)). \(remaining) remaining."
    }

    private static func streetName(of maneuver: Maneuver) -> String? {
        guard let street = maneuver.streetName?.trimmingCharacters(in: .whitespacesAndNewlines), !street.isEmpty else { return nil }
        return street
    }

    private static func capitalizingFirst(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func lowercasingFirst(_ text: String) -> String {
        text.prefix(1).lowercased() + text.dropFirst()
    }
}

extension RouteStatus {
    var title: String? {
        switch self {
        case .onRoute: nil
        case .offRoute: "Off route"
        case .rerouting: "Rerouting"
        case .rerouteFailed: "Reroute failed"
        case .arrived: "Arrived"
        }
    }
}

extension ManeuverType {
    var title: String {
        switch self {
        case .depart: "Depart"
        case .continue: "Continue"
        case .slightRight: "Slight right"
        case .right: "Right"
        case .sharpRight: "Sharp right"
        case .slightLeft: "Slight left"
        case .left: "Left"
        case .sharpLeft: "Sharp left"
        case .uTurn: "U-turn"
        case .arrive: "Arrive"
        }
    }
}
