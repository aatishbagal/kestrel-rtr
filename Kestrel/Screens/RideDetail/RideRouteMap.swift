import MapKit
import SwiftUI

struct RideRoute {
    static let minimumSpanMetres = 600.0

    let coordinates: [CLLocationCoordinate2D]
    private let sampleIndices: [Int]

    init?(samples: [RideSample]) {
        var coordinates: [CLLocationCoordinate2D] = []
        var sampleIndices: [Int] = []
        for (index, sample) in samples.enumerated() {
            guard let latitude = sample.latitude, let longitude = sample.longitude,
                  (sample.horizontalAccuracy ?? 0) <= RideTrack.maxHorizontalAccuracy
            else { continue }
            coordinates.append(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
            sampleIndices.append(index)
        }
        guard coordinates.count >= 2 else { return nil }
        self.coordinates = coordinates
        self.sampleIndices = sampleIndices
    }

    var start: CLLocationCoordinate2D { coordinates[0] }
    var end: CLLocationCoordinate2D { coordinates[coordinates.count - 1] }

    // The route's bounds with room around it for the start and end markers.
    var region: MKCoordinateRegion {
        let rect = MKPolyline(coordinates: coordinates, count: coordinates.count).boundingMapRect
        let minimum = MKMapPointsPerMeterAtLatitude(start.latitude) * Self.minimumSpanMetres
        let width = max(rect.width * 1.7, minimum)
        let height = max(rect.height * 1.7, minimum)
        let padded = MKMapRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
        return MKCoordinateRegion(padded)
    }

    func coordinate(nearestSample index: Int) -> CLLocationCoordinate2D {
        var low = 0
        var high = sampleIndices.count - 1
        while low < high {
            let middle = (low + high) / 2
            if sampleIndices[middle] < index {
                low = middle + 1
            } else {
                high = middle
            }
        }
        if low > 0, index - sampleIndices[low - 1] < sampleIndices[low] - index {
            low -= 1
        }
        return coordinates[low]
    }
}

struct RideRouteMap: View {
    let route: RideRoute
    var highlighted: CLLocationCoordinate2D?

    var body: some View {
        Map(initialPosition: .region(route.region), interactionModes: []) {
            MapPolyline(coordinates: route.coordinates)
                .stroke(Color.bone, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            Marker("Start", systemImage: "flag", coordinate: route.start)
                .tint(Color.bone)
            Marker("End", systemImage: "flag.checkered", coordinate: route.end)
                .tint(Color.bone)
            if let highlighted {
                Marker("Position", systemImage: "motorcycle", coordinate: highlighted)
                    .tint(Color.bone)
                    .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {}
        .clipShape(RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous))
        .accessibilityLabel("Route map")
    }
}
