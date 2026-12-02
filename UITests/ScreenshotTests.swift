import XCTest

/// اسکرین‌شات‌های اپ روی شبیه‌ساز با دادهٔ نمونه (`-shot <mode>`، بدونِ شبکه)، تمِ روشن و تیره.
final class ScreenshotTests: XCTestCase {
    private var dir: String { ProcessInfo.processInfo.environment["SHOT_DIR"] ?? "/tmp/tarjome-shots" }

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
        capture("photo", "02-photo")
        capture("voice", "03-voice")
        capture("doc", "04-doc")
        capture("history", "05-history")
        capture("ask", "06-ask")
        capture("wallet", "07-wallet")
        capture("home", "08-home-dark", dark: true)
    }
}
