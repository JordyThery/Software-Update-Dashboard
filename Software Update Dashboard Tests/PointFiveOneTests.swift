import Foundation
import Testing
import JTKit
import JTKitTestSupport
@testable import Software_Update_Dashboard

/// 0.5.1: a refresh with unread status reports or without its devices is
/// shown but not saved or notified from; a deleted connection’s data can be
/// deleted on this Mac; Inspect says when it ran; the tracked Blueprint
/// follows a rename; notification rules that can’t be read are kept aside.
/// Made-up organizations on the mock network, made-up values only.
@MainActor
struct PointFiveOneSetup {
    let model: DashboardModel
    let organizations: TwoOrganizations
    let a: Connection
    let b: Connection
    let defaults: UserDefaults
    let history: StatusHistory
    let cacheFolders: URL

    static let iPads = SeveralConnectionsSetup.iPads

    /// Two connections, each tracking the iPad Blueprint (under `names`, by connection).
    init(_ name: String, names: (String, String) = (iPads, iPads), connectionNames: (String, String) = ("Organization A", "Organization B"))
        async throws {
        let organizations = TwoOrganizations()
        self.organizations = organizations
        let a = TwoOrganizations.connection(connectionNames.0, host: TwoOrganizations.hostA)
        let b = TwoOrganizations.connection(connectionNames.1, host: TwoOrganizations.hostB)
        self.a = a
        self.b = b
        defaults = TestFiles.defaults(name)
        let connections = ConnectionsModel.preview(defaults: defaults)
        try connections.saved.save(AppConnection(connection: a), secrets: [.main: "secret-a"])
        try connections.saved.save(AppConnection(connection: b), secrets: [.main: "secret-b"])
        connections.activeID = a.id
        connections.testSession = organizations.mock.session
        let blueprintID = TwoOrganizations.outside(DemoSoftwareUpdate.iPadBlueprintID)
        TrackedBlueprintList.save([
            TrackedBlueprint(connectionID: a.id, blueprintID: blueprintID, blueprintName: names.0),
            TrackedBlueprint(connectionID: b.id, blueprintID: blueprintID, blueprintName: names.1),
        ], to: defaults)
        history = StatusHistory(folder: TestFiles.folder(name))
        cacheFolders = TestFiles.folder("\(name)-caches")
        let catalog = try await TwoOrganizations.releases()
        model = DashboardModel(connections: connections, history: history, releases: { catalog }, cacheFolders: cacheFolders)
    }

    func tracked(_ connection: Connection) throws -> TrackedBlueprint {
        try #require(TrackedBlueprintList.load(from: defaults).first { $0.connectionID == connection.id })
    }
}

@Suite("0.5.1", .serialized)
@MainActor
struct PointFiveOneTests {
    // MARK: Status not read

    @Test("Status not read: shown with its warning, not counted, not saved, never notified from or compared with")
    func statusNotRead() async throws {
        let setup = try await PointFiveOneSetup("not-read")
        let model = setup.model
        let tracked = try setup.tracked(setup.a)
        await model.notifier.setRule(NotificationRule(shareLevel: 10, failedOrStuck: true), for: tracked.id, demo: false)

        // a complete refresh: saved, the one to compare with
        await model.refresh(tracked.id)
        let first = try #require(model.results[tracked.id])
        #expect(model.standings[tracked.id] == .complete)
        #expect(model.snapshots(tracked.id).count == 1)
        #expect(first.devices.contains { $0.category == .failed })

        // the status reports can’t be read: shown, with the warning, but not saved and not notified from
        setup.organizations.setStatusFailing(true, for: TwoOrganizations.hostA)
        await model.refresh(tracked.id)
        let partial = try #require(model.results[tracked.id])
        let notRead = partial.devices.count { $0.category == .notRead }
        #expect(notRead > 0)
        #expect(partial.counts.notRead == notRead)
        #expect(partial.counts[.notRead] == notRead)
        #expect(!partial.devices.filter { $0.category == .notRead }.isEmpty)
        // not measured: in no count, and not in “updatable”
        #expect(partial.counts.total == partial.devices.count - notRead - partial.counts.targetUnknown)
        #expect(partial.problems.contains(try #require(StatusCategory.notReadWarning(notRead))))
        #expect(partial.problems.contains(try #require(RefreshStanding.statusNotRead(notRead).note)))
        #expect(model.standings[tracked.id] == .statusNotRead(notRead))
        #expect(model.isIncomplete(tracked.id))
        #expect(model.snapshots(tracked.id).count == 1)
        #expect(model.notifier.posted.isEmpty)
        // the Overview, the sidebar and the menu bar item keep the last complete refresh, and say why
        #expect(abs((model.latestCounts(tracked.id)?.date ?? .distantPast).timeIntervalSince(first.date)) < 0.01)
        #expect(model.latestCounts(tracked.id)?.counts == first.counts)
        #expect(model.incompleteLine(tracked.id)?.contains("showing the last complete refresh") == true)
        // the text summary says it too
        #expect(model.summary(tracked.id)?.contains(StatusCategory.notReadWarning(notRead)!) == true)

        // readable again: compared with the first refresh, not the partial one, so nothing is “newly failed”
        setup.organizations.setStatusFailing(false, for: TwoOrganizations.hostA)
        await model.refresh(tracked.id)
        #expect(model.standings[tracked.id] == .complete)
        #expect(!model.isIncomplete(tracked.id))
        #expect(model.snapshots(tracked.id).count == 2)
        #expect(model.notifier.posted.isEmpty)
    }

    @Test("How a refresh counts: complete, status not read, or empty where the one before had devices")
    func standing() {
        let device = Sample.classify(Sample.iPad("1"), nil)
        var unread = device
        unread.category = .notRead
        #expect(RefreshStanding(devices: [device], before: nil) == .complete)
        #expect(RefreshStanding(devices: [device, unread], before: [device]) == .statusNotRead(1))
        #expect(RefreshStanding(devices: [], before: [device]) == .empty)
        // no devices before either (or no refresh before): an empty Blueprint, saved as such
        #expect(RefreshStanding(devices: [], before: []) == .complete)
        #expect(RefreshStanding(devices: [], before: nil) == .complete)
        #expect(RefreshStanding.empty.note?.contains("isn’t saved in the history") == true)
        #expect(RefreshStanding.complete.note == nil)
    }

    @Test("No notifications from the first refresh with devices after one without")
    func noNoticesAfterEmpty() {
        var failed = Sample.classify(Sample.iPad("1"), nil)
        failed.category = .failed
        let rule = NotificationRule(shareLevel: 90, failedOrStuck: true)
        #expect(RefreshNotices.between(previous: [], current: [failed], rule: rule, name: "B").isEmpty)
        #expect(RefreshNotices.between(previous: [Sample.classify(Sample.iPad("2"), nil)], current: [failed], rule: rule, name: "B")
            .contains { $0.body.contains("newly failed") })
    }

    @Test("Counts leave out the devices not read; history with and without them reads")
    func countsAndHistory() throws {
        let onTarget = Sample.classify(Sample.iPad("1", os: "27.0.1"), nil)
        var unread = Sample.classify(Sample.iPad("2"), nil)
        unread.category = .notRead
        let counts = CategoryCounts([onTarget, unread])
        #expect(counts.total == 1 && counts.notRead == 1 && counts[.onTarget] == 1)
        // saved by the measured categories only
        let data = try JSONEncoder().encode(counts)
        let names = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Int])
        #expect(names["not-read"] == nil)
        // a snapshot never keeps an unmeasured device, and an older one without the category still reads
        let snapshot = HistorySnapshot(date: Sample.now, target: "Version 27.0.1", devices: [onTarget, unread])
        #expect(snapshot.devices.count == 1)
        #expect(snapshot.rules == HistorySnapshot.currentRules && HistorySnapshot.currentRules == 4)
        let decoded = try JSONDecoder().decode(CategoryCounts.self, from: Data(#"{"on-target":3,"failed":1}"#.utf8))
        #expect(decoded.total == 4 && decoded.notRead == 0)
        // a device saved as not read decodes (newer history read by this version)
        let device = try JSONDecoder().decode(DeviceStatus.self, from: try JSONEncoder().encode(unread))
        #expect(device.category == .notRead)
    }

    @Test("The rules number moved: the chart marks the first refresh of this version")
    func rulesMark() {
        let old = HistoryEntry(date: Sample.now, target: "T", ruleKey: "k", counts: CategoryCounts([]), scope: nil, rules: 3, targets: [])
        let new = HistoryEntry(date: Sample.now.addingTimeInterval(3_600), target: "T", ruleKey: "k", counts: CategoryCounts([]), scope: nil,
                               rules: HistorySnapshot.currentRules, targets: [])
        #expect(HistoryMark.marks([old, new]).first?.kinds == [.counting])
    }

    // MARK: Deleted connections

    @Test("Deleting a connection’s data removes its tracked Blueprints, history, caches and rules, nothing else")
    func deletedConnectionData() async throws {
        let setup = try await PointFiveOneSetup("deleted")
        let model = setup.model
        let keep = try setup.tracked(setup.a)
        let gone = try setup.tracked(setup.b)
        for id in [keep.id, gone.id] {
            try setup.history.save(HistorySnapshot(date: Sample.now, target: nil, devices: []), for: id)
            await model.notifier.setRule(NotificationRule(shareLevel: 90), for: id, demo: false)
        }
        for connection in [setup.a, setup.b] {
            try FileManager.default.createDirectory(at: setup.cacheFolders.appending(path: connection.id.uuidString), withIntermediateDirectories: true)
        }
        // nothing is left over while both are saved
        #expect(model.leftoverOfRemovedConnections() == nil)

        let record = try #require(model.connections.saved.record(id: setup.b.id))
        try model.connections.saved.delete(id: setup.b.id)
        model.connections.connectionWasDeleted(record)
        #expect(model.connections.lastDeleted?.id == setup.b.id)
        let data = try #require(model.leftover(ofDeleted: setup.b.id, name: "Organization B"))
        #expect(data.blueprints.map(\.id) == [gone.id])
        #expect(data.cacheConnections == [setup.b.id])
        #expect(data.title == "Also delete the data of “Organization B” on this Mac?")
        #expect(data.message.contains("1 tracked Blueprint with its history") && data.message.contains("its content caches"))

        await model.deleteLeftover(data)
        #expect(TrackedBlueprintList.load(from: setup.defaults).map(\.id) == [keep.id])
        #expect(setup.history.entries(for: gone.id).isEmpty)
        #expect(setup.history.entries(for: keep.id).count == 1)
        #expect(!FileManager.default.fileExists(atPath: setup.cacheFolders.appending(path: setup.b.id.uuidString).path))
        #expect(FileManager.default.fileExists(atPath: setup.cacheFolders.appending(path: setup.a.id.uuidString).path))
        #expect(model.notifier.rules[gone.id] == nil && model.notifier.rules[keep.id] != nil)
        #expect(model.leftoverOfRemovedConnections() == nil)
        // a saved connection is never asked about
        #expect(model.leftover(ofDeleted: setup.a.id, name: "Organization A") == nil)
    }

    @Test("Data of connections removed before is found and deleted; the saved connections’ data stays")
    func removedEarlier() async throws {
        let setup = try await PointFiveOneSetup("removed-earlier")
        let model = setup.model
        let keep = try setup.tracked(setup.a)
        try setup.history.save(HistorySnapshot(date: Sample.now, target: nil, devices: []), for: keep.id)
        // left by a connection deleted with an earlier version: a history folder, a cache folder and a rule
        let orphan = UUID()
        try setup.history.save(HistorySnapshot(date: Sample.now, target: nil, devices: []), for: orphan)
        let removedConnection = UUID()
        try FileManager.default.createDirectory(at: setup.cacheFolders.appending(path: removedConnection.uuidString), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: setup.cacheFolders.appending(path: setup.a.id.uuidString), withIntermediateDirectories: true)
        await model.notifier.setRule(NotificationRule(shareLevel: 90), for: orphan, demo: false)

        let data = try #require(model.leftoverOfRemovedConnections())
        #expect(data.connectionName == nil)
        #expect(data.blueprints.isEmpty)
        #expect(data.orphanHistories == [orphan])
        #expect(data.cacheConnections == [removedConnection])
        #expect(data.orphanRules == [orphan])
        #expect(data.title == "Delete the data left by deleted connections on this Mac?")

        await model.deleteLeftover(data)
        #expect(model.leftoverOfRemovedConnections() == nil)
        #expect(setup.history.entries(for: orphan).isEmpty)
        #expect(setup.history.entries(for: keep.id).count == 1)
        #expect(FileManager.default.fileExists(atPath: setup.cacheFolders.appending(path: setup.a.id.uuidString).path))
        #expect(TrackedBlueprintList.load(from: setup.defaults).count == 2)
    }

    // MARK: Inspect, rename, rules, reports

    @Test("An Inspect keeps its time, and says when a refresh came after it")
    func inspectTime() async throws {
        let connections = ConnectionsModel.preview(defaults: TestFiles.defaults("inspect-time"))
        connections.demo.isOn = true
        let model = DashboardModel(connections: connections, history: StatusHistory(folder: TestFiles.folder("inspect-time")))
        let tracked = try #require(model.trackedBlueprints.first { $0.blueprintName == PointFiveOneSetup.iPads })
        await model.refresh(tracked.id)
        let result = try #require(model.results[tracked.id])
        let device = try #require(result.devices.first { $0.name == "Field iPad 11" })
        #expect(model.inspectionLine(of: device, in: tracked.id) == nil)
        await model.inspect([device], in: tracked.id)
        let inspected = try #require(model.inspectionDate(of: device, in: tracked.id))
        #expect(model.inspectionLine(of: device, in: tracked.id)?.contains("before the last refresh") == false)
        await model.refresh(tracked.id)
        #expect(model.inspectionDate(of: device, in: tracked.id) == inspected)
        #expect(model.inspectionLine(of: device, in: tracked.id)?.hasSuffix(", before the last refresh") == true)

        let line = DashboardModel.inspectionLine(Sample.now, refreshed: Sample.now.addingTimeInterval(60), now: Sample.now.addingTimeInterval(3 * 3_600))
        #expect(line.hasPrefix("Inspected ") && line.hasSuffix(", before the last refresh"))
        #expect(!DashboardModel.inspectionLine(Sample.now, refreshed: Sample.now.addingTimeInterval(-60), now: Sample.now).contains("before"))
    }

    @Test("A Blueprint renamed in Jamf Pro: the tracked name follows after a refresh")
    func renamed() async throws {
        let setup = try await PointFiveOneSetup("renamed", names: ("Old Name", PointFiveOneSetup.iPads))
        let tracked = try setup.tracked(setup.a)
        #expect(tracked.blueprintName == "Old Name")
        await setup.model.refresh(tracked.id)
        #expect(setup.model.tracked(tracked.id)?.blueprintName == PointFiveOneSetup.iPads)
        #expect(setup.model.results[tracked.id]?.tracked.blueprintName == PointFiveOneSetup.iPads)
        #expect(try setup.tracked(setup.a).blueprintName == PointFiveOneSetup.iPads)
    }

    @Test("Notification rules that can’t be read are copied aside once, never lost")
    func unreadableRules() throws {
        let defaults = TestFiles.defaults("rules-unreadable")
        defaults.set(Data("not json".utf8), forKey: Notifier.rulesKey)
        let log = ActivityLog()
        let notifier = Notifier(defaults: defaults, activityLog: log)
        #expect(notifier.rules.isEmpty)
        let copies = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("\(Notifier.rulesKey).unreadable") }
        #expect(copies.count == 1)
        #expect(defaults.data(forKey: try #require(copies.first)) == Data("not json".utf8))
        // the next launch finds the same value: no second copy
        _ = Notifier(defaults: defaults, activityLog: log)
        #expect(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("\(Notifier.rulesKey).unreadable") }.count == 1)
        // readable rules read as before
        let fine = TestFiles.defaults("rules-readable")
        let id = UUID()
        fine.set(try JSONEncoder().encode([id.uuidString: NotificationRule(shareLevel: 80)]), forKey: Notifier.rulesKey)
        #expect(Notifier(defaults: fine, activityLog: log).rules[id]?.shareLevel == 80)
    }

    @Test("Same-named connections: each one’s report is numbered, and the result says so")
    func sameNamedReports() async throws {
        let setup = try await PointFiveOneSetup("same-names", connectionNames: ("Organization", "Organization"))
        let model = setup.model
        model.connections.allChoice.isChosen = true
        #expect(model.connectionIDsInView.count == 2)
        #expect(model.reportConnectionName(setup.a.id) == "Organization")
        #expect(model.reportConnectionName(setup.b.id) == "Organization (2)")
        #expect(model.reportName(connection: setup.b.id, day: Sample.now).hasPrefix("Organization (2) Report"))
        #expect(model.repeatedConnectionNames == ["Organization"])
        var reports = DashboardModel.ConnectionReports()
        reports.repeatedNames = ["Organization"]
        #expect(reports.problemTitle == "Reports Saved")
        #expect(reports.problemText.contains("“Organization (2)”"))
    }

    @Test("This Mac’s time zone is named with its offset")
    func zoneNames() throws {
        #expect(ThisMacZone.utcOffset(0) == "UTC")
        #expect(ThisMacZone.utcOffset(3_600) == "UTC+1")
        #expect(ThisMacZone.utcOffset(-3 * 3_600) == "UTC-3")
        #expect(ThisMacZone.utcOffset(5 * 3_600 + 1_800) == "UTC+5:30")
        let zone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        #expect(ThisMacZone.name(zone, at: Sample.now) == "Asia/Tokyo, UTC+9")
        #expect(ThisMacZone.deadlinesLine(zone, at: Sample.now).contains("(Asia/Tokyo, UTC+9)"))
        let summary = StatusSummary.text(group: "G", devices: [], measuredAgainst: nil, previous: nil, staleDays: 30)
        #expect(summary.contains("  Times:      this Mac’s time zone, \(ThisMacZone.name())"))
    }

    // MARK: Demo Mode

    @Test("Demo Mode: a device of the other organization opens it; the situation stays when the connections held change")
    func demoItems() async throws {
        let connections = ConnectionsModel.preview(defaults: TestFiles.defaults("demo-items"))
        connections.demo.isOn = true
        let model = DashboardModel(connections: connections, history: StatusHistory(folder: TestFiles.folder("demo-items")))
        let europe = try #require(connections.demoChoice.connections.first { $0.id == Connection.demoJamfPlatformEurope.id })
        let other = try #require(TrackedBlueprintList.demo(connectionID: europe.id).first)
        #expect(connections.demoChoice.selectedID != europe.id)
        // the model follows the connections on its own task: let it start first
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.show(trackedID: other.id))
        #expect(connections.demoChoice.selectedID == europe.id)
        // a Blueprint that doesn’t exist leaves no device waiting
        #expect(!model.show(trackedID: UUID()))

        // only the connections held change (Settings › Automation): the Demo Situation stays
        // the window switched to it, and opened the Blueprint
        await eventually("the window shows the other organization") { model.selection == .blueprint(other.id) }
        await model.setDemoSituation(.notificationsOff)
        connections.readsEveryConnection = true
        model.connectionChanged(keeping: Set(model.connectionIDsHeld))
        #expect(model.demoSituation == .notificationsOff)
        connections.readsEveryConnection = false
    }
}
