import MapKit
import RideActivity
import UIKit

// The dark map behind the 4x4 widget's parked marker, drawn once per parked spot and widget size.
struct ParkedMap {
    static let height: CGFloat = 96
    static let margin: CGFloat = 16
    // The same distance at which the app's map shows a place.
    static let cameraDistance: CLLocationDistance = 800

    let cache: WidgetMapCache

    @MainActor
    func image(of parked: WidgetSnapshot.Location, widgetWidth: CGFloat, scale: CGFloat) async -> UIImage? {
        let size = CGSize(width: widgetWidth - 2 * Self.margin, height: Self.height)
        guard size.width > 0 else { return nil }
        let key = WidgetMapCache.Key(location: parked, width: size.width, height: size.height, scale: scale)
        if let data = cache.image(for: key), let image = UIImage(data: data, scale: scale) {
            return image
        }
        let options = MKMapSnapshotter.Options()
        options.camera = MKMapCamera(
            lookingAtCenter: CLLocationCoordinate2D(latitude: parked.latitude, longitude: parked.longitude),
            fromDistance: Self.cameraDistance,
            pitch: 0,
            heading: 0
        )
        options.size = size
        options.traitCollection = UITraitCollection {
            $0.userInterfaceStyle = .dark
            $0.displayScale = scale
        }
        guard let image = try? await MKMapSnapshotter(options: options).start().image else { return nil }
        if let data = image.pngData() {
            cache.save(data, for: key)
        }
        return image
    }
}
