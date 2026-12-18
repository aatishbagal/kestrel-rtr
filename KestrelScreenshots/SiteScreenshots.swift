import XCTest
import UIKit

// Takes the website's iPhone pictures from demo mode: the Garage, then a sortie with navigation, first in
// landscape (the hero) and then in portrait. Each ride picture is a burst of frames, saved only while the simulated
// bike is in the range the site wants. The portrait RPM tile animates every change, so its burst is denser: pick a
// sharp frame from it. Run by site/tools/screenshots/capture.sh, which sets SCREENSHOT_DIR and the simulator.
final class SiteScreenshots: XCTestCase {
    private static let speedRange = 60...80
    private static let gearRange = 3...4
    // The simulated bike picks a new riding style each time the app starts; some never cruise in range.
    private static let attempts = 6

    @MainActor func testSiteScreens() throws {
        continueAfterFailure = false
        let folder = URL(filePath: try XCTUnwrap(ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], "SCREENSHOT_DIR not set"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssert(UIAccessibility.isReduceMotionEnabled, "Turn on Reduce Motion first, or the dashboard's numbers blur")
        let shots = Shots(folder: folder)

        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = [
            "-settings.demo.isOn", "YES",
            "-AppleLanguages", "(en-GB)",
            "-AppleLocale", "en_GB@currency=INR",
        ]
        app.launch()

        app.tabBars.buttons["Garage"].tap()
        XCTAssert(app.buttons.matching(label: "Fuel,").firstMatch.waitForExistence(timeout: 10))
        sleep(1)
        try shots.save("garage")
        try shots.crop("garage", app: app, from: app.buttons.matching(label: "Fuel,").firstMatch, to: app.buttons.matching(label: "Documents,").firstMatch)

        for attempt in 1...Self.attempts {
            if attempt > 1 {
                XCUIDevice.shared.orientation = .portrait
                app.terminate()
                app.launch()
            }
            try startSortieNavigatingHome(app)
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            guard try shots.burst("dashboard", app: app, count: 8, every: 1, waiting: 90, speeds: Self.speedRange, gears: Self.gearRange) > 0 else { continue }
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
            let saved = try shots.burst("ride", app: app, count: 24, every: 0.3, waiting: 180, speeds: Self.speedRange, gears: Self.gearRange)
            XCTAssertGreaterThan(saved, 0, "ride: the bike left the range")
            return
        }
        XCTFail("dashboard: no riding style reached the range in \(Self.attempts) attempts")
    }

    @MainActor private func startSortieNavigatingHome(_ app: XCUIApplication) throws {
        let tabs = app.tabBars
        tabs.buttons["Navigate"].tap()
        let go = app.buttons["Go to Home"]
        XCTAssert(go.waitForExistence(timeout: 10))
        go.tap()
        let start = app.buttons["Start"]
        XCTAssert(start.waitForExistence(timeout: 10))
        start.tap()
        sleep(2)

        tabs.buttons["Home"].tap()
        let sortie = app.buttons.matching(label: "Start sortie").firstMatch
        XCTAssert(sortie.waitForExistence(timeout: 10))
        for _ in 0..<4 where !sortie.isHittable { app.swipeUp() }
        sortie.tap()
        sleep(2)
        let slider = app.buttons["Slide to start"]
        XCTAssert(slider.waitForExistence(timeout: 10))
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)))
        XCTAssert(app.descendants(matching: .any).matching(label: "Slide to end ride").firstMatch.waitForExistence(timeout: 15))
        sleep(2)
    }
}

@MainActor
private struct Shots {
    let folder: URL

    // Upright, as the screen was seen. capture.sh removes the file's metadata later.
    func save(_ name: String) throws {
        let image = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let upright = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
        try XCTUnwrap(upright.pngData()).write(to: folder.appending(path: "\(name).png"))
    }

    // The Garage card on the site: the Fuel, Service and Documents boxes with a margin, in screenshot pixels.
    func crop(_ name: String, app: XCUIApplication, from top: XCUIElement, to bottom: XCUIElement, margin: CGFloat = 10) throws {
        let image = XCUIScreen.main.screenshot().image
        let scale = image.size.width * image.scale / app.frame.width
        let rect = CGRect(x: top.frame.minX - margin, y: top.frame.minY - margin, width: top.frame.width + 2 * margin, height: bottom.frame.maxY - top.frame.minY + 2 * margin)
        let pixels = [rect.minX, rect.minY, rect.width, rect.height].map { String(Int(($0 * scale).rounded())) }
        try pixels.joined(separator: " ").write(to: folder.appending(path: "\(name).crop"), atomically: true, encoding: .utf8)
    }

    // Waits for a moment in range, then saves frames while it stays in range. Returns how many.
    func burst(_ name: String, app: XCUIApplication, count: Int, every interval: TimeInterval, waiting seconds: TimeInterval, speeds: ClosedRange<Int>, gears: ClosedRange<Int>) throws -> Int {
        var log = ""
        var saved = 0
        let deadline = Date.now.addingTimeInterval(seconds)
        while saved < count, Date.now < deadline {
            let reading = Reading(app)
            if let speed = reading.speed, let gear = reading.gear, speeds.contains(speed), gears.contains(gear) {
                saved += 1
                let frame = String(format: "%@-%02d", name, saved)
                try save(frame)
                log += "\(frame) speed \(speed) gear \(gear) rpm \(reading.rpm.map(String.init) ?? "-") navigating \(reading.isNavigating)\n"
            }
            usleep(UInt32(interval * 1_000_000))
        }
        try log.write(to: folder.appending(path: "\(name).log"), atomically: true, encoding: .utf8)
        return saved
    }
}

@MainActor
private struct Reading {
    var speed: Int?
    var gear: Int?
    var rpm: Int?
    var isNavigating = false

    // Reads the spoken text: the landscape dashboard speaks one summary, "72 kilometres per hour, gear 3, 6,400 RPM, ...";
    // the portrait screen speaks speed as the speedometer's value and gear and RPM as "3, Gear" and "6400, RPM".
    init(_ app: XCUIApplication) {
        let any = app.descendants(matching: .any)
        let summary = any.matching(NSPredicate(format: "label MATCHES %@", #"^\d+ kilometres per hour, .*"#)).firstMatch
        let text: String
        if summary.exists {
            text = summary.label
        } else {
            let speed = any.matching(NSPredicate(format: "label == 'Speed'")).firstMatch
            let gear = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", #"^\d, Gear$"#)).firstMatch
            let rpm = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", #"^[\d,]+, RPM$"#)).firstMatch
            text = [
                speed.exists ? (speed.value as? String) : nil,
                gear.exists ? "gear \(gear.label.prefix(1))" : nil,
                rpm.exists ? "\(rpm.label.dropLast(5)) RPM" : nil,
            ].compactMap { $0 }.joined(separator: ", ")
        }
        speed = Self.first(#"^(\d+) kilometres per hour"#, in: text)
        gear = Self.first(#"gear (\d)\b"#, in: text)
        rpm = Self.first(#"([\d,]+) RPM"#, in: text)
        isNavigating = any.matching(NSPredicate(format: "label BEGINSWITH 'Navigating to'")).firstMatch.exists
    }

    private static func first(_ pattern: String, in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        for index in 1..<match.numberOfRanges {
            if let range = Range(match.range(at: index), in: text) {
                return Int(text[range].filter(\.isNumber))
            }
        }
        return nil
    }
}

private extension XCUIElementQuery {
    func matching(label prefix: String) -> XCUIElementQuery {
        matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
    }
}
