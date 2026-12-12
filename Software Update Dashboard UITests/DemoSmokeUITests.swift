import JTKitUITestSupport
import XCTest

/// The release check's UI smoke tests, in demo mode: the same sample
/// Blueprints every run, no tenant, nothing saved. Run one at a time by
/// `Scripts/release-check.sh`; minutes, not hours.
final class DemoSmokeUITests: JTKitUITestCase {
    private let iPadBlueprint = "Contoso – iPad Update"
    private let macBlueprint = "Contoso – Mac Update"

    override var appName: String { "Software Update Dashboard" }

    override func launchApp() {
        launchInDemo()
    }

    override func didLaunch() {
        let main = app.windows.firstMatch
        XCTAssertTrue(main.waitForExistence(timeout: 20), "The main window did not open")
        if main.frame.width < 1300 {
            let zoom = app.menuBars.menuItems["Zoom"].firstMatch
            if zoom.exists { zoom.click() }
        }
    }

    /// The overview lists both sample Blueprints with their progress.
    func test1Overview() {
        XCTAssertTrue(window(titled: "Overview").waitForExistence(timeout: 20), "The overview did not open")
        XCTAssertTrue(app.outlines.staticTexts[iPadBlueprint].waitForExistence(timeout: 20), "The iPad Blueprint isn't in the sidebar")
        XCTAssertTrue(app.outlines.staticTexts[macBlueprint].exists, "The Mac Blueprint isn't in the sidebar")
        XCTAssertTrue(anyContaining("updatable on target").waitForExistence(timeout: 30), "The overview shows no progress")
    }

    func test2About() {
        checkAbout()
    }

    func test3SettingsTabs() {
        checkSettingsTabs(["General", "Connections", "Automation", "Updates"])
    }

    func test4ConnectionsEditor() {
        // Made-up values: the connection lives only in this run's in-memory list.
        checkConnectionsEditor { settings in
            let fields = settings.textFields.allElementsBoundByIndex
            guard let index = fields.firstIndex(where: { ($0.placeholderValue ?? "") == "From Jamf Account" }) else {
                return XCTFail("No Environment ID field")
            }
            self.type(UUID().uuidString, into: fields[index])
            if index + 1 < fields.count { self.type("jtktest-client", into: fields[index + 1]) }
            self.type("jtktest-secret", into: settings.secureTextFields.firstMatch)
        }
    }

    /// A Blueprint's dashboard: its rule, progress, categories and history.
    func test5Dashboard() {
        openBlueprint(iPadBlueprint)
        XCTAssertTrue(anyContaining("updatable devices on their target").waitForExistence(timeout: 30), "The dashboard shows no progress")
        XCTAssertTrue(anyContaining("Target unknown").exists, "The category cards are missing")
        XCTAssertTrue(any("History").exists, "The history is missing")
        XCTAssertTrue(anyContaining("so earlier counts don’t compare").exists, "The history's markers aren't listed")
    }

    /// A device's detail, then Inspect finds its likely cause.
    func test6DeviceInspect() {
        openBlueprint(iPadBlueprint)
        tap(app.radioButtons["Devices"].firstMatch, timeout: 10)
        tap(deviceRow("Field iPad 06"), timeout: 20)
        XCTAssertTrue(any("Reported by the device").waitForExistence(timeout: 10), "The deadline's source isn't shown")
        let inspect = app.buttons["Inspect"].firstMatch
        scrollIntoView(inspect)
        tap(inspect)
        XCTAssertTrue(any("Likely cause").waitForExistence(timeout: 30), "Inspect found no likely cause")
        XCTAssertTrue(app.buttons["Inspect Again"].waitForExistence(timeout: 10), "Inspect Again isn't offered")
    }

    /// Demo Situation › Apple's Release Data Unreachable: the refresh stops,
    /// the previous one stays with a banner; Sample Data brings it back.
    func test7AppleDataUnreachable() {
        openBlueprint(iPadBlueprint)
        XCTAssertTrue(anyContaining("updatable devices on their target").waitForExistence(timeout: 30), "The dashboard didn't load")
        chooseDemoSituation("Apple’s Release Data Unreachable")
        XCTAssertTrue(anyContaining("Apple’s release data couldn’t be read").waitForExistence(timeout: 30), "No banner says the refresh stopped")
        XCTAssertTrue(app.buttons["Try Again"].exists, "The banner has no Try Again")
        XCTAssertTrue(anyContaining("updatable devices on their target").exists, "The previous refresh isn't kept")
        chooseDemoSituation("Sample Data")
        XCTAssertTrue(waitForGone(anyContaining("Apple’s release data couldn’t be read")), "The banner stayed after Sample Data")
    }

    /// Demo Situation › Saved List Unreadable: the banner, then Start a New
    /// List empties the demo's list (in memory only).
    func test8UnreadableList() {
        XCTAssertTrue(app.outlines.staticTexts[iPadBlueprint].waitForExistence(timeout: 20))
        chooseDemoSituation("Saved List Unreadable")
        XCTAssertTrue(anyContaining("couldn’t be read. A copy was kept").waitForExistence(timeout: 20), "The unreadable-list banner isn't shown")
        XCTAssertTrue(app.buttons["Show Copy in Finder"].exists, "The banner has no Show Copy in Finder")
        tap(app.buttons["Start a New List…"].firstMatch)
        tap(dialogButton("Start a New List"))
        XCTAssertTrue(waitForGone(app.outlines.staticTexts[iPadBlueprint]), "The list wasn't started anew")
        XCTAssertFalse(anyContaining("couldn’t be read. A copy was kept").exists, "The banner stayed")
    }

    /// Stop Tracking asks first, then removes the Blueprint (the demo's, in memory).
    func test9StopTracking() {
        openBlueprint(iPadBlueprint)
        tap(app.menuBars.menuBarItems["Blueprint"])
        tap(app.menuItems["Stop Tracking…"])
        XCTAssertTrue(anyContaining("Nothing changes in Jamf.").waitForExistence(timeout: 10), "The confirmation doesn't say Jamf is untouched")
        tap(dialogButton("Stop Tracking and Delete History"))
        XCTAssertTrue(waitForGone(app.outlines.staticTexts[iPadBlueprint]), "The Blueprint is still tracked")
        XCTAssertTrue(app.outlines.staticTexts[macBlueprint].exists, "The other Blueprint went too")
    }

    /// Both exports save a file: the device list as CSV and the summary,
    /// each only once the Save panel shows this test's own folder
    /// (JTKit's `saveInTestFolder`).
    func test10Exports() throws {
        openBlueprint(iPadBlueprint)
        XCTAssertTrue(anyContaining("updatable devices on their target").waitForExistence(timeout: 30), "The dashboard didn't load")
        tap(app.menuBars.menuBarItems["Blueprint"])
        tap(app.menuItems["Export Device List as CSV…"])
        try saveInTestFolder()
        let csv = try XCTUnwrap(waitForFile(ending: ".csv"), "The device list wasn't saved")
        XCTAssertTrue(try String(contentsOf: csv, encoding: .utf8).contains("Field iPad 06"), "The CSV doesn't list the devices")

        tap(app.menuBars.menuBarItems["Blueprint"])
        tap(app.menuItems["Export Summary…"])
        try saveInTestFolder()
        let summary = try XCTUnwrap(waitForFile(ending: ".txt"), "The summary wasn't saved")
        XCTAssertTrue(try String(contentsOf: summary, encoding: .utf8).contains(iPadBlueprint), "The summary doesn't name the Blueprint")
    }

    func test11ActivityLog() {
        openBlueprint(iPadBlueprint)
        XCTAssertTrue(anyContaining("updatable devices on their target").waitForExistence(timeout: 30), "The dashboard didn't load")
        checkActivityLog()
    }

    func test12DemoTitles() {
        tap(app.menuBars.menuBarItems[appName])
        tap(app.menuItems["About \(appName)"])
        XCTAssertTrue(window(titled: "About \(appName)").waitForExistence(timeout: 10))
        app.typeKey("l", modifierFlags: [.command, .shift])
        XCTAssertTrue(window(titled: "Activity Log").waitForExistence(timeout: 10))
        openSettings()
        checkDemoTitles()
    }

    /// Export Report of All Blueprints as PDF saves a PDF, only once the
    /// Save panel shows this test's own folder; in Demo Mode its name says so.
    func test13ReportPDF() throws {
        openBlueprint(iPadBlueprint)
        XCTAssertTrue(anyContaining("updatable devices on their target").waitForExistence(timeout: 30), "The dashboard didn't load")
        tap(app.menuBars.menuBarItems["Blueprint"])
        tap(app.menuItems["Export Report of All Blueprints as PDF…"])
        try saveInTestFolder()
        let pdf = try XCTUnwrap(waitForFile(ending: ".pdf"), "The report wasn't saved")
        XCTAssertTrue(pdf.lastPathComponent.contains("(Demo)"), "The report's name doesn't say Demo")
        let data = try Data(contentsOf: pdf)
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)) && data.count > 10_000, "The report isn't a PDF with content")
    }

    /// Find a Device finds the pilot iPad in the Blueprint's first refresh of
    /// this launch; after the next refresh it has left the Blueprint's scope,
    /// and the device list says so.
    func test14LeftTheScope() {
        openBlueprint(iPadBlueprint)
        XCTAssertTrue(anyContaining("updatable devices on their target").waitForExistence(timeout: 30), "The dashboard didn't load")
        tap(app.menuBars.menuBarItems["Device"])
        tap(app.menuItems["Find a Device…"])
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Serial number or name")).firstMatch
        type("Pilot iPad 01", into: field)
        tap(app.buttons["Show Device"].firstMatch, timeout: 10)
        XCTAssertTrue(deviceRow("Pilot iPad 01").waitForExistence(timeout: 20), "Find a Device didn't open the pilot iPad")
        tap(app.buttons["Refresh"].firstMatch, timeout: 10)
        XCTAssertTrue(anyContaining("has left the Blueprint’s scope").waitForExistence(timeout: 30),
                      "The device list doesn't say the pilot iPad has left the Blueprint's scope")
        XCTAssertFalse(deviceRow("Pilot iPad 01").exists, "The pilot iPad is still listed")
    }

    /// Demo Situation › Server Time Zone Set Wrong: the dashboard warns, and
    /// Settings › Connections shows the demo connection's zone with the
    /// warning; Use UTC there ends the situation.
    func test15ServerTimeZoneSituation() {
        openBlueprint(iPadBlueprint)
        XCTAssertTrue(anyContaining("updatable devices on their target").waitForExistence(timeout: 30), "The dashboard didn't load")
        chooseDemoSituation("Server Time Zone Set Wrong")
        XCTAssertTrue(anyContaining("server time zone in Settings › Connections looks wrong").waitForExistence(timeout: 30),
                      "The dashboard doesn't say the server time zone looks wrong")
        let settings = openSettings()
        tap(settings.toolbars.buttons["Connections"])
        XCTAssertTrue(settings.staticTexts["Europe/Amsterdam"].waitForExistence(timeout: 10), "The demo connection's zone isn't shown")
        XCTAssertTrue(settings.staticTexts.containing(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@",
                                                                  "looks wrong", "looks wrong")).firstMatch.exists,
                      "The warning isn't shown in Settings › Connections")
        tap(settings.buttons["Use UTC"].firstMatch)
        XCTAssertTrue(waitForGone(settings.staticTexts["Europe/Amsterdam"]), "Use UTC didn't end the situation")
        close(settings)
        XCTAssertTrue(waitForGone(anyContaining("server time zone in Settings › Connections looks wrong")),
                      "The dashboard still warns after Use UTC")
    }

    /// Content Caches: the sample caches with their health, the caching
    /// Blueprint, a cache's detail with its trend, the No Caching Blueprint filter, and
    /// the caches by site on the Mac Blueprint's dashboard.
    func test16ContentCaches() {
        openSidebar("Content Caches")
        XCTAssertTrue(window(titled: "Content Caches").waitForExistence(timeout: 20), "Content Caches didn't open")
        XCTAssertTrue(any("Contoso – Content Caches").waitForExistence(timeout: 30), "The caching Blueprint isn't shown")
        XCTAssertTrue(deviceRow("Studio Mac 05").waitForExistence(timeout: 20), "The caches aren't listed")
        XCTAssertTrue(deviceRow("Loaner Mac 01").exists, "The faulty cache isn't listed")
        tap(deviceRow("Studio Mac 05"))
        XCTAssertTrue(any("Cache pressure 72 % in the last hour").waitForExistence(timeout: 10), "The detail doesn't say why")
        XCTAssertTrue(any("Trend").exists, "The detail has no trend")
        tap(app.radioButtons["No Caching Blueprint"].firstMatch, timeout: 10)
        XCTAssertTrue(deviceRow("Studio Mac 07").waitForExistence(timeout: 10), "The cache without a caching Blueprint isn't listed")
        XCTAssertTrue(any("No caching Blueprint").exists, "The row doesn't say it has no caching Blueprint")
        XCTAssertTrue(waitForGone(deviceRow("Studio Mac 05")), "The filter didn't hide the planned caches")

        openBlueprint(macBlueprint)
        XCTAssertTrue(any("Content Caches by Site").waitForExistence(timeout: 30), "The dashboard has no caches by site")
        XCTAssertTrue(any("Rotterdam Studio").exists, "A site without a cache isn't listed")
    }

    /// Connection › All Connections (Demo): the Overview has a section per
    /// demo organization, the sidebar lists each one's Blueprints under its
    /// name, and the Mac update's name, the same in both, is there twice.
    func test17AllConnections() {
        chooseAllConnections()
        XCTAssertTrue(anyContaining("2 connections").waitForExistence(timeout: 30), "The Overview has no line across the connections")
        XCTAssertTrue(app.outlines.staticTexts["Contoso Europe – iPad Update"].waitForExistence(timeout: 20),
                      "Contoso Europe's Blueprint isn't in the sidebar")
        XCTAssertTrue(app.outlines.staticTexts[iPadBlueprint].exists, "Contoso's Blueprint isn't in the sidebar")
        XCTAssertEqual(app.outlines.staticTexts.matching(NSPredicate(format: "value == %@ OR label == %@", macBlueprint, macBlueprint)).count,
                       2, "The Mac update isn't listed once per organization")
        XCTAssertTrue(any("Contoso Europe (Demo)").exists, "Contoso Europe has no section")
        XCTAssertFalse(anyContaining("couldn’t be read").exists, "A connection failed with Sample Data")
    }

    /// Demo Situation › One Connection Can't Be Read, with All Connections:
    /// Contoso Europe's section says so with Try Again, Contoso is read;
    /// Sample Data reads both again.
    func test18OneConnectionUnreadable() {
        chooseAllConnections()
        XCTAssertTrue(app.outlines.staticTexts["Contoso Europe – iPad Update"].waitForExistence(timeout: 20), "All Connections didn't open")
        chooseDemoSituation("One Connection Can’t Be Read")
        XCTAssertTrue(anyContaining("1 connection couldn’t be read").waitForExistence(timeout: 60), "The line across doesn't count the failure")
        XCTAssertTrue(anyContaining("Couldn’t be read:").exists, "Contoso Europe's section doesn't say why")
        XCTAssertTrue(app.buttons["Try Again"].exists, "The section has no Try Again")
        XCTAssertTrue(anyContaining("updatable on target").exists, "Contoso wasn't read")
        chooseDemoSituation("Sample Data")
        XCTAssertTrue(waitForGone(anyContaining("couldn’t be read"), timeout: 60), "The failure stayed after Sample Data")
    }

    /// Find a Device with All Connections (Demo): it starts on All
    /// Connections and finds Contoso Europe's Mac; This Connection
    /// (Contoso) doesn't, and Search All Connections finds it again.
    func test19FindDeviceScope() {
        chooseAllConnections()
        XCTAssertTrue(app.outlines.staticTexts["Contoso Europe – iPad Update"].waitForExistence(timeout: 20), "All Connections didn't open")
        XCTAssertTrue(anyContaining("updatable on target").waitForExistence(timeout: 30), "The overview shows no progress")
        tap(app.menuBars.menuBarItems["Device"])
        tap(app.menuItems["Find a Device…"])
        XCTAssertTrue(anyContaining("in all connections").waitForExistence(timeout: 10), "Find a Device doesn't start on All Connections")
        let field = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Serial number or name")).firstMatch
        type("Office Mac 01", into: field)
        // a match's name in the list, not the field's own text
        let match = app.descendants(matching: .any).matching(NSPredicate(
            format: "elementType != %d AND (label BEGINSWITH %@ OR value BEGINSWITH %@)",
            XCUIElement.ElementType.textField.rawValue, "Office Mac 01", "Office Mac 01")).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 10), "All Connections doesn't find Contoso Europe's Mac")
        tap(app.radioButtons["This Connection"].firstMatch)
        XCTAssertTrue(anyContaining("in Contoso (Demo)").waitForExistence(timeout: 10), "The hint doesn't name the connection")
        XCTAssertTrue(waitForGone(match, timeout: 10), "This Connection still lists Contoso Europe's Mac")
        tap(app.buttons["Search All Connections"].firstMatch)
        XCTAssertTrue(match.waitForExistence(timeout: 10), "Search All Connections doesn't find it again")
        tap(app.buttons["Cancel"].firstMatch)
    }

    /// Content Caches with All Connections (Demo): a line per organization,
    /// both organizations' caches in one table with the single page's
    /// columns, and the filter next to the count.
    func test20AllConnectionsCaches() {
        chooseAllConnections()
        XCTAssertTrue(app.outlines.staticTexts["Contoso Europe – iPad Update"].waitForExistence(timeout: 20), "All Connections didn't open")
        openSidebar("Content Caches")
        XCTAssertTrue(deviceRow("Studio Mac 05").waitForExistence(timeout: 30), "Contoso's caches aren't listed")
        XCTAssertTrue(deviceRow("Office Mac 01").waitForExistence(timeout: 30), "Contoso Europe's caches aren't listed")
        XCTAssertTrue(app.groups.matching(NSPredicate(format: "label BEGINSWITH %@", "Contoso Europe (Demo),")).firstMatch.exists,
                      "Contoso Europe has no line")
        XCTAssertTrue(deviceRow("72%").exists, "The table has no Pressure")
        tap(app.radioButtons["Needs Attention"].firstMatch)
        XCTAssertTrue(waitForGone(deviceRow("Office Mac 01"), timeout: 10), "The filter didn't hide the caches that are OK")
        XCTAssertTrue(deviceRow("Studio Mac 05").exists, "The filter hid a cache with a warning")
        tap(app.radioButtons["All"].firstMatch)
    }

    // MARK: Helpers

    /// Connection › All Connections (Demo).
    private func chooseAllConnections() {
        XCTAssertTrue(window(titled: "Overview").waitForExistence(timeout: 20), "The overview did not open")
        tap(app.menuBars.menuBarItems["Connection"])
        tap(app.menuItems["All Connections (Demo)"])
    }

    /// Selects a tracked Blueprint in the sidebar; its window title follows.
    private func openBlueprint(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        openSidebar(name)
        XCTAssertTrue(window(titled: name).waitForExistence(timeout: 20), "\(name) didn't open", file: file, line: line)
    }

    /// Blueprint › Demo Situation › `situation`.
    private func chooseDemoSituation(_ situation: String) {
        tap(app.menuBars.menuBarItems["Blueprint"])
        tap(app.menuItems["Demo Situation"])
        tap(app.menuItems[situation])
    }

    /// A device's name in the device table (SwiftUI exposes a text as its value).
    private func deviceRow(_ name: String) -> XCUIElement {
        // SwiftUI's Table is exposed as an outline, like the sidebar
        app.outlines.staticTexts.matching(NSPredicate(format: "value == %@ OR label == %@", name, name)).firstMatch
    }

    private func waitForGone(_ element: XCUIElement, timeout: TimeInterval = 20) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }

    /// The file a Save panel wrote into this test's folder.
    private func waitForFile(ending suffix: String, timeout: TimeInterval = 15) -> URL? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let files = (try? FileManager.default.contentsOfDirectory(at: testFolder, includingPropertiesForKeys: nil)) ?? []
            if let file = files.first(where: { $0.lastPathComponent.hasSuffix(suffix) }) { return file }
            sleep(1)
        }
        return nil
    }
}
