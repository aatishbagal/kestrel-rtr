import Foundation

// Chooses the state the widgets show and its words. No text here holds a date or a time.
public struct WidgetContent: Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        case parked
        case noParkedSpot
        case noBike
        case recordingRide
        case recordingSortie
    }

    public static let unknown = "—"
    static let shortPlaceLength = 14

    public let status: Status
    public let parkedName: String?
    public let fuelBars: Int?
    public let odometerKm: Int?
    public let week: WidgetSnapshot.Week?

    public init(_ snapshot: WidgetSnapshot?, at now: Date = .now, calendar: Calendar = .current) {
        parkedName = snapshot?.parked?.name
        fuelBars = snapshot?.fuelBars
        odometerKm = snapshot?.odometerKm
        week = snapshot?.week?.current(at: now, calendar: calendar)
        status = switch snapshot?.recording {
        case .ride: .recordingRide
        case .sortie: .recordingSortie
        case .idle, nil:
            if snapshot?.parked != nil {
                .parked
            } else if snapshot?.hasBikeData == true {
                .noParkedSpot
            } else {
                .noBike
            }
        }
    }

    public var isRecording: Bool {
        status == .recordingRide || status == .recordingSortie
    }

    // During an auto-detected ride the button still starts a sortie, by turning that ride into one.
    public var endsRecording: Bool {
        status == .recordingSortie
    }

    public var canWalkToBike: Bool {
        status == .parked
    }

    public var lead: String {
        switch status {
        case .parked, .noParkedSpot: "Parked"
        case .noBike: "Kestrel"
        case .recordingRide: "Ride recording"
        case .recordingSortie: "Sortie recording"
        }
    }

    public var place: String {
        switch status {
        case .parked: parkedName ?? Self.noSpot
        case .noParkedSpot: Self.noSpot
        case .noBike: "Pair your bike in Kestrel"
        case .recordingRide, .recordingSortie: parkedName.map { "From \($0)" } ?? Self.noSpot
        }
    }

    // The lock screen's rectangle is too narrow for the whole sentence.
    public var lockScreenPlace: String {
        status == .noBike ? "Pair your bike" : place
    }

    public var fuelCaption: String {
        "Fuel \(fuelBars.map { "\($0) of \(WidgetSnapshot.fuelBarCount)" } ?? Self.unknown)"
    }

    public var fuelFraction: String {
        fuelBars.map { "\($0)/\(WidgetSnapshot.fuelBarCount)" } ?? Self.unknown
    }

    public var inline: String {
        switch status {
        case .parked: "\(Self.shortPlace(parkedName ?? Self.noSpot)) · fuel \(fuelFraction)"
        case .recordingRide, .recordingSortie: "Recording · fuel \(fuelFraction)"
        case .noParkedSpot, .noBike: "Fuel \(fuelFraction)"
        }
    }

    public var mapNote: String? {
        switch status {
        case .parked: nil
        case .noParkedSpot, .noBike: "No map yet."
        case .recordingRide, .recordingSortie: "Map returns when you park."
        }
    }

    public func odometer(locale: Locale = .current) -> String {
        odometerKm?.formatted(.number.locale(locale)) ?? Self.unknown
    }

    public func weekDistance(locale: Locale = .current) -> String {
        week.map { ($0.distance / 1000).formatted(.number.precision(.fractionLength(1)).locale(locale)) } ?? Self.unknown
    }

    // Follows the distance: "km · 3 rides".
    public var weekDetail: String? {
        week.map { "km · \($0.rideCount) \($0.rideCount == 1 ? "ride" : "rides")" }
    }

    public var spokenFuel: String {
        fuelBars.map { "Fuel \($0) of \(WidgetSnapshot.fuelBarCount) bars." } ?? "Fuel not available."
    }

    public var spokenSummary: String {
        let place = switch status {
        case .parked: "Bike parked at \(place)."
        case .noParkedSpot, .noBike: "\(place)."
        case .recordingRide, .recordingSortie: "\(lead). \(place)."
        }
        return "\(place) \(spokenFuel)"
    }

    // The first part of a name, up to 14 characters, cut between words where it can be.
    static func shortPlace(_ name: String) -> String {
        let first = name.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? name
        guard first.count > shortPlaceLength else { return first }
        let cut = first.prefix(shortPlaceLength + 1)
        let words = cut.lastIndex(where: \.isWhitespace).map { cut[..<$0] } ?? first.prefix(shortPlaceLength)
        return words.trimmingCharacters(in: .whitespaces)
    }

    private static let noSpot = "No parked spot yet"
}
