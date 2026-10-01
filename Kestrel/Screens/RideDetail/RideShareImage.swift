import MapKit
import SwiftUI

// ImageRenderer can't draw a live Map, so the shared image uses a map snapshot with the route drawn over it.
enum RideShareImage {
    static let width: CGFloat = 390

    static func render(ride: Ride, route: RideRoute?, scale: CGFloat) async -> UIImage? {
        let grid = BentoGrid(width: width - 32)
        let mapSize = CGSize(width: width - 32, height: grid.span(2))
        let map = if let route { await snapshot(of: route, size: mapSize) } else { RouteSnapshot?.none }
        let renderer = ImageRenderer(content: RideShareCard(ride: ride, map: map, grid: grid)
            .environment(\.colorScheme, .dark))
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.uiImage
    }

    private static func snapshot(of route: RideRoute, size: CGSize) async -> RouteSnapshot? {
        let options = MKMapSnapshotter.Options()
        options.region = route.region
        options.size = size
        options.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic)
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        return RouteSnapshot(
            image: snapshot.image,
            points: route.coordinates.map { snapshot.point(for: $0) }
        )
    }
}

struct RouteSnapshot {
    let image: UIImage
    let points: [CGPoint]
}

private struct RideShareCard: View {
    let ride: Ride
    let map: RouteSnapshot?
    let grid: BentoGrid

    var body: some View {
        VStack(alignment: .leading, spacing: BentoGrid.spacing) {
            RideDetailHeader(ride: ride)
            if let map {
                route(map)
            }
            RideStatsGrid(ride: ride, grid: grid)
            Text("Recorded with Kestrel")
                .font(.kestrelCaption)
                .foregroundStyle(Color.boneSecondary)
                .padding(.top, 4)
        }
        .padding(16)
        .frame(width: RideShareImage.width, alignment: .leading)
        .background(Color.background)
    }

    private func route(_ map: RouteSnapshot) -> some View {
        ZStack(alignment: .topLeading) {
            Image(uiImage: map.image)
            Path { path in
                path.addLines(map.points)
            }
            .stroke(Color.bone, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: map.image.size.width, height: map.image.size.height)
        .clipShape(RoundedRectangle(cornerRadius: KestrelRadius.box, style: .continuous))
    }
}
