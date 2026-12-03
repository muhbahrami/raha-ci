import XCTest

/// Store screenshots on the simulator with sample data (`-shot <screen>`, no network).
final class ScreenshotTests: XCTestCase {
    private var dir: String { ProcessInfo.processInfo.environment["SHOT_DIR"] ?? "/tmp/tasbih-shots" }

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }

    private func capture(_ mode: String, _ name: String, dark: Bool = false) {
        let app = XCUIApplication()
        app.launchArguments = ["-shot", mode] + (dark ? ["-dark"] : [])
        app.launch()
        _ = app.staticTexts.firstMatch.waitForExistence(timeout: 30)
        sleep(3)
        let s = XCUIScreen.main.screenshot()
        let att = XCTAttachment(screenshot: s)
        att.name = name
        att.lifetime = .keepAlways
        add(att)
        try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        app.terminate()
    }

    func testStoreScreens() {
        capture("home", "01-counter")
        capture("khatm", "02-khatm")
        capture("stats", "03-stats")
        capture("home", "04-counter-dark", dark: true)
    }
}
