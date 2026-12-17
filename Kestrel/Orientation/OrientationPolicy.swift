import UIKit

// The one place that decides which orientations Kestrel allows. Every screen is portrait until its
// landscape design exists, except the ride screen during a ride.
@MainActor
final class OrientationPolicy {
    static let shared = OrientationPolicy()

    // Set to true to let every screen rotate.
    nonisolated static let isPortraitLockLifted = false

    private(set) var mask: UIInterfaceOrientationMask
    private let apply: @MainActor (UIInterfaceOrientationMask) -> Void

    init(apply: @escaping @MainActor (UIInterfaceOrientationMask) -> Void = OrientationPolicy.updateScenes) {
        self.apply = apply
        mask = Self.mask(isRideScreenPresented: false, isRideActive: false)
    }

    nonisolated static func mask(
        isRideScreenPresented: Bool,
        isRideActive: Bool,
        isPortraitLockLifted: Bool = OrientationPolicy.isPortraitLockLifted
    ) -> UIInterfaceOrientationMask {
        isPortraitLockLifted || (isRideScreenPresented && isRideActive) ? .allButUpsideDown : .portrait
    }

    func update(isRideScreenPresented: Bool, isRideActive: Bool) {
        let next = Self.mask(isRideScreenPresented: isRideScreenPresented, isRideActive: isRideActive)
        guard next != mask else { return }
        mask = next
        apply(next)
    }

    private static func updateScenes(to mask: UIInterfaceOrientationMask) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        }
    }
}

final class KestrelAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationPolicy.shared.mask
    }
}
