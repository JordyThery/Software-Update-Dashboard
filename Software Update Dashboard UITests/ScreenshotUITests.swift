import JTKitUITestSupport
import XCTest

/// The README's and the website's screenshots, in demo mode (Contoso's
/// sample Blueprints, no real identifiers). Not part of the release check.
/// Run with
/// xcodebuild test -project "Software Update Dashboard.xcodeproj" -scheme "Software Update Dashboard Release Check"
///   -only-testing:"Software Update Dashboard UITests/ScreenshotUITests"
/// and export the attachments (xcrun xcresulttool export attachments),
/// scaled to 1800 pixels wide: testScreenshots gives docs/screenshot.png
/// (the dashboard), testCachesScreenshot docs/screenshot-caches.png,
/// testAllConnectionsScreenshot docs/screenshot-all-connections.png.
final class ScreenshotUITests: JTKitUITestCase {
    override var appName: String { "Software Update Dashboard" }

    override func setUpWithError() throws {
        try XCTSkipIf(Self.isReleaseCheck, "Screenshots aren’t part of the release check")
        try super.setUpWithError()
    }

    /// Light appearance whatever the Mac is set to, so every screenshot matches.
    override func launchApp() {
        launchInDemo(arguments: ["-AppleLanguages", "(en-US)", "-AppleLocale", "en_US", "-NSRequiresAquaSystemAppearance", "YES"])
    }

    override func didLaunch() {
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20), "The main window did not open")
        tap(app.menuBars.menuBarItems["Window"])
        tap(app.menuItems["Zoom"])
        sleep(2)
    }

    func testScreenshots() {
        let main = app.windows.firstMatch
        XCTAssertTrue(anyContaining("updatable on target").waitForExistence(timeout: 30), "The overview shows no progress")

        openSidebar("Contoso – iPad Update")
        XCTAssertTrue(anyContaining("updatable devices on their target").waitForExistence(timeout: 30), "The dashboard didn't load")
        sleep(2)
        // the README's, and the website's dashboard
        keep(main.screenshot(), named: "screenshot")
    }

    /// Content Caches with a cache's detail: docs/screenshot-caches.png.
    func testCachesScreenshot() {
        let main = app.windows.firstMatch
        openSidebar("Content Caches")
        let row = deviceRow("Studio Mac 05")
        XCTAssertTrue(row.waitForExistence(timeout: 30), "The caches aren't listed")
        tap(row)
        XCTAssertTrue(any("Trend").waitForExistence(timeout: 10), "The detail didn't open")
        sleep(2)
        keep(main.screenshot(), named: "screenshot-caches")

        // the Mac Blueprint's dashboard with its caches by site (for the design review, not the README)
        openSidebar("Contoso – Mac Update")
        let bySite = any("Content Caches by Site")
        XCTAssertTrue(bySite.waitForExistence(timeout: 30), "The dashboard has no caches by site")
        scrollIntoView(bySite)
        sleep(1)
        keep(main.screenshot(), named: "screenshot-by-site")
    }

    /// The Overview with All Connections (Demo): a section per demo
    /// organization (docs/screenshot-all-connections.png).
    func testAllConnectionsScreenshot() {
        let main = app.windows.firstMatch
        tap(app.menuBars.menuBarItems["Connection"])
        tap(app.menuItems["All Connections (Demo)"])
        XCTAssertTrue(anyContaining("2 connections").waitForExistence(timeout: 30), "All Connections didn't open")
        XCTAssertTrue(app.outlines.staticTexts["Contoso Europe – iPad Update"].waitForExistence(timeout: 20), "Contoso Europe isn't listed")
        XCTAssertTrue(anyContaining("updatable on target").waitForExistence(timeout: 30), "The overview shows no progress")
        sleep(3)
        keep(main.screenshot(), named: "screenshot-all-connections")
    }

    /// A device's name in the device table (SwiftUI exposes a text as its value).
    private func deviceRow(_ name: String) -> XCUIElement {
        // SwiftUI's Table is exposed as an outline, like the sidebar
        app.outlines.staticTexts.matching(NSPredicate(format: "value == %@ OR label == %@", name, name)).firstMatch
    }

    private func keep(_ screenshot: XCUIScreenshot, named name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
