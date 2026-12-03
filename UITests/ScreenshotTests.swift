import XCTest

/// Store screenshots on the simulator with sample data (`-shot <screen>`, no network).
final class ScreenshotTests: XCTestCase {
    private var dir: String { ProcessInfo.processInfo.environment["SHOT_DIR"] ?? "/tmp/hesabyar-shots" }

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
        capture("home", "01-home")
        capture("loan", "02-loan")
        capture("gold", "03-gold")
        capture("currency", "04-currency")
        capture("percent", "05-percent")
        capture("dates", "06-dates")
        capture("home", "07-home-dark", dark: true)
    }
}
