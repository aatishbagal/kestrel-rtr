import XCTest

// Takes the website's widget pictures from the home screen: the app icon turned into the small widget, then the
// medium one. capture.sh first writes the widgets' snapshot file with demo values; the app in demo mode writes none.
final class WidgetScreenshots: XCTestCase {
    @MainActor func testHomeScreenWidgets() throws {
        continueAfterFailure = false
        let folder = URL(filePath: try XCTUnwrap(ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], "SCREENSHOT_DIR not set"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        XCUIDevice.shared.orientation = .portrait
        XCUIDevice.shared.press(.home)
        sleep(2)
        let kestrel = home.icons["Kestrel"]
        XCTAssert(kestrel.waitForExistence(timeout: 10))
        for _ in 0..<4 where !kestrel.isHittable { home.swipeLeft(); sleep(1) }

        for (size, name) in [("Small widget", "widget-small"), ("Medium-sized widget", "widget-medium")] {
            kestrel.press(forDuration: 1.2)
            let button = home.buttons[size]
            XCTAssert(button.waitForExistence(timeout: 5), "no \(size) in the icon's menu")
            button.tap()
            sleep(4)
            let widget = kestrel.scrollViews.firstMatch
            XCTAssert(widget.exists)
            let shot = XCUIScreen.main.screenshot()
            let scale = shot.image.size.width * shot.image.scale / home.frame.width
            let pixels = [widget.frame.minX, widget.frame.minY, widget.frame.width, widget.frame.height].map { String(Int(($0 * scale).rounded())) }
            try XCTUnwrap(shot.image.pngData()).write(to: folder.appending(path: "\(name).png"))
            try pixels.joined(separator: " ").write(to: folder.appending(path: "\(name).crop"), atomically: true, encoding: .utf8)
        }
    }
}
