import CoreLocation
import Foundation
import MapKit

@MainActor
protocol PlaceGeocoder: AnyObject {
    func placeName(latitude: Double, longitude: Double) async -> String?
}

@MainActor
final class MapKitPlaceGeocoder: PlaceGeocoder {
    func placeName(latitude: Double, longitude: Double) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: latitude, longitude: longitude)) else {
            return nil
        }
        do {
            guard let item = try await request.mapItems.first else { return nil }
            return PlaceNaming.name(
                shortAddress: item.address?.shortAddress,
                itemName: item.name,
                cityName: item.addressRepresentations?.cityName
            )
        } catch {
            return nil
        }
    }
}

enum PlaceNaming {
    // Picks the neighbourhood from an address such as "30/24, Nityanand Society, Dhankawadi, Pune",
    // skipping house numbers and the city, and falls back to the map item's own name.
    static func name(shortAddress: String?, itemName: String?, cityName: String?) -> String? {
        let parts = (shortAddress ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { part in
                !part.isEmpty
                    && part.first?.isNumber == false
                    && !(cityName?.localizedCaseInsensitiveContains(part) ?? false)
            }
        let candidates = [parts.last, itemName, cityName].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
        return candidates.first { !$0.isEmpty }
    }

    static func fallbackName(latitude: Double, longitude: Double) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(4)).locale(Locale(identifier: "en_US_POSIX"))
        return "\(latitude.formatted(style)), \(longitude.formatted(style))"
    }
}
