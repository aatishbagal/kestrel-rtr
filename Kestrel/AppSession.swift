import Foundation
import Observation
import SwiftUI

// Holds the services the app runs on now and swaps them when demo mode goes on or off.
@Observable
final class AppSession {
    let demoMode: DemoMode
    private(set) var services: AppServices

    // Made once, and only when needed: a launch in demo mode opens neither the rider's store nor Bluetooth. Kept
    // while demo mode runs, because two containers must not open the same iCloud store.
    @ObservationIgnored private var real: AppServices?
    @ObservationIgnored private let makeReal: () -> AppServices
    @ObservationIgnored private let makeDemo: () throws -> AppServices
    @ObservationIgnored private var scenePhase: ScenePhase?

    init(
        demoMode: DemoMode,
        makeReal: @escaping () -> AppServices,
        makeDemo: @escaping () throws -> AppServices
    ) {
        self.demoMode = demoMode
        self.makeReal = makeReal
        self.makeDemo = makeDemo
        if demoMode.isOn, let demo = try? makeDemo() {
            services = demo
        } else {
            let real = makeReal()
            self.real = real
            services = real
            // Sample data that cannot be made must not leave the switch on over the rider's own data.
            demoMode.exit()
        }
        demoMode.obstacle = { [weak self] in
            guard let services = self?.services, !services.isDemo else { return nil }
            return services.demoObstacle
        }
        demoMode.onChange = { [weak self] isOn in
            self?.demoModeChanged(isOn: isOn)
        }
    }

    func start() {
        services.start()
    }

    func scenePhaseChanged(to phase: ScenePhase) {
        scenePhase = phase
        services.scenePhaseChanged(to: phase)
    }

    private func demoModeChanged(isOn: Bool) {
        guard isOn != services.isDemo else { return }
        if isOn {
            guard let demo = try? makeDemo() else {
                demoMode.exit()
                return
            }
            services.suspend()
            services = demo
        } else {
            services.end()
            let real = real ?? makeReal()
            self.real = real
            services = real
        }
        services.start()
        if let scenePhase {
            services.scenePhaseChanged(to: scenePhase)
        }
    }
}
