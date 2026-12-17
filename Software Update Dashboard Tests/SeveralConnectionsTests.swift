import Foundation
import Testing
import JTKit
import JTKitTestSupport
import PDFKit
@testable import Software_Update_Dashboard

/// Two made-up organizations behind one `MockServer`: each host answered by
/// its own JTKit demo Platform server holding Contoso’s software update
/// samples, Apple’s release data comes from Demo Mode’s. A host can
/// be made slow or made to refuse (403), one at a time.
nonisolated final class TwoOrganizations: Sendable {
    static let hostA = "org-a.sud-test.invalid"
    static let hostB = "org-b.sud-test.invalid"
    static let hostC = "org-c.sud-test.invalid"
    static let hostD = "org-d.sud-test.invalid"

    let mock: MockServer
    private let router: Router

    init(now: Date = Date()) {
        let router = Router(now: now)
        self.router = router
        mock = MockServer { request in try router.respond(request) }
    }

    /// The host’s requests from now on wait this long (0: none).
    func setDelay(_ seconds: TimeInterval, for host: String) { router.set { $0.delays[host] = seconds } }
    /// The host refuses every request with 403 while on.
    func setRefusing(_ on: Bool, for host: String) { router.set { if on { $0.refusing.insert(host) } else { $0.refusing.remove(host) } } }

    /// The host refuses every device’s status report (403) while on: a read that fails, not “no report” (404).
    func setStatusFailing(_ on: Bool, for host: String) {
        router.set { if on { $0.statusFailing.insert(host) } else { $0.statusFailing.remove(host) } }
    }

    /// The host refuses the sign-in with 401 while on, as Jamf answers a wrong client secret.
    func setSignInRefused(_ on: Bool, for host: String) {
        router.set { if on { $0.signInRefused.insert(host) } else { $0.signInRefused.remove(host) } }
    }

    /// The requests that reached a host.
    func requests(to host: String) -> [RecordedRequest] { mock.requests.filter { $0.url.host() == host } }

    /// Apple’s release data, read once from Demo Mode’s release server (JTKit’s demo network).
    @MainActor static func releases() async throws -> AppleReleases.Catalog {
        let demo = ConnectionsModel.preview(defaults: TestFiles.defaults("releases"))
        demo.demo.isOn = true
        return try await demo.appleReleases().catalog()
    }

    /// JTKit refuses to send its reserved demo IDs over anything but its demo
    /// network, so the samples’ IDs are seen here under another made-up prefix.
    static let reservedPrefix = DemoSamples.uuidPrefix
    static let testPrefix = "11111111-0000-4000-8000-"

    /// A sample ID as the app sees it.
    static func outside(_ id: String) -> String {
        id.replacingOccurrences(of: reservedPrefix, with: testPrefix, options: .caseInsensitive)
    }

    static func mapped(_ data: Data, from: String, to: String) -> Data {
        guard let text = String(data: data, encoding: .utf8) else { return data }
        return Data(text.replacingOccurrences(of: from, with: to, options: .caseInsensitive).utf8)
    }

    static func connection(_ name: String, host: String) -> Connection {
        Connection(name: name, service: .jamfPlatform, region: .us, environmentID: UUID().uuidString.lowercased(),
                   hostOverride: host, clientID: "client-\(host.prefix(5))")
    }

    private final class Router: @unchecked Sendable {
        struct Switches {
            var delays: [String: TimeInterval] = [:]
            var refusing: Set<String> = []
            var signInRefused: Set<String> = []
            var statusFailing: Set<String> = []
        }
        private let lock = NSLock()
        private var switches = Switches()
        private var servers: [String: DemoJamfPlatformServer] = [:]
        private let now: Date

        init(now: Date) {
            self.now = now
        }

        /// The host’s demo server, made on its first request.
        private func server(for host: String) -> DemoJamfPlatformServer? {
            let hosts = [TwoOrganizations.hostA, TwoOrganizations.hostB, TwoOrganizations.hostC, TwoOrganizations.hostD]
            guard hosts.contains(host) else { return nil }
            lock.lock()
            defer { lock.unlock() }
            if let made = servers[host] { return made }
            let platform = DemoJamfPlatformServer()
            DemoSoftwareUpdate.install(on: platform, now: now)
            servers[host] = platform
            return platform
        }

        func set(_ change: (inout Switches) -> Void) {
            lock.lock()
            change(&switches)
            lock.unlock()
        }

        func respond(_ request: RecordedRequest) throws -> MockResponse {
            let host = request.url.host() ?? ""
            lock.lock()
            let current = switches
            lock.unlock()
            guard let server = server(for: host) else { throw URLError(.cannotFindHost) }
            var response: MockResponse
            if current.signInRefused.contains(host) && request.url.lastPathComponent == "token" {
                response = .json(401, #"{"error":"unauthorized_client","error_description":"Invalid client or Invalid client credentials"}"#)
            } else if current.statusFailing.contains(host) && request.url.path().hasSuffix("/status-items") {
                response = .json(403, #"{"httpStatus":403,"errors":[{"code":"FORBIDDEN","description":"Refused by the test"}]}"#)
            } else if current.refusing.contains(host) {
                response = .json(403, #"{"httpStatus":403,"errors":[{"code":"FORBIDDEN","description":"Refused by the test"}]}"#)
            } else {
                let inside = URL(string: request.url.absoluteString.replacingOccurrences(
                    of: TwoOrganizations.testPrefix, with: TwoOrganizations.reservedPrefix, options: .caseInsensitive)) ?? request.url
                let answer = server.respond(to: DemoRequest(method: request.method, url: inside, headers: request.headers,
                                                            body: TwoOrganizations.mapped(request.body, from: TwoOrganizations.testPrefix,
                                                                                          to: TwoOrganizations.reservedPrefix)))
                response = MockResponse(status: answer.status, headers: answer.headers,
                                        body: TwoOrganizations.mapped(answer.body, from: TwoOrganizations.reservedPrefix,
                                                                      to: TwoOrganizations.testPrefix))
            }
            response.delay = current.delays[host] ?? 0
            return response
        }
    }
}

/// A dashboard on saved connections to the two organizations, read through the mock network.
@MainActor
struct SeveralConnectionsSetup {
    let model: DashboardModel
    let organizations: TwoOrganizations
    let a: Connection
    let b: Connection
    /// More connections, each tracking the iPad Blueprint (`extra`).
    let extras: [Connection]
    let defaults: UserDefaults
    let history: StatusHistory

    static let iPads = "Contoso – iPad Update"
    static let macs = "Contoso – Mac Update"

    /// - Parameter tracked: per connection (0: a, 1: b), the Blueprints it tracks.
    init(_ name: String, tracked: [(Int, String)] = [(0, iPads), (1, iPads)], extra: [Connection] = []) async throws {
        let organizations = TwoOrganizations()
        self.organizations = organizations
        let a = TwoOrganizations.connection("Organization A", host: TwoOrganizations.hostA)
        let b = TwoOrganizations.connection("Organization B", host: TwoOrganizations.hostB)
        self.a = a
        self.b = b
        defaults = TestFiles.defaults(name)
        let connections = ConnectionsModel.preview(defaults: defaults)
        try connections.saved.save(AppConnection(connection: a), secrets: [.main: "secret-a"])
        try connections.saved.save(AppConnection(connection: b), secrets: [.main: "secret-b"])
        for connection in extra { try connections.saved.save(AppConnection(connection: connection), secrets: [.main: "secret"]) }
        extras = extra
        connections.activeID = a.id
        connections.testSession = organizations.mock.session
        let list = tracked.map { index, blueprint in
            TrackedBlueprint(connectionID: index == 0 ? a.id : b.id,
                             blueprintID: TwoOrganizations.outside(blueprint == Self.iPads ? DemoSoftwareUpdate.iPadBlueprintID
                                                                                            : DemoSoftwareUpdate.macBlueprintID),
                             blueprintName: blueprint)
        }
        let more = extra.map { TrackedBlueprint(connectionID: $0.id, blueprintID: TwoOrganizations.outside(DemoSoftwareUpdate.iPadBlueprintID),
                                                blueprintName: Self.iPads) }
        TrackedBlueprintList.save(list + more, to: defaults)
        let history = StatusHistory(folder: TestFiles.folder(name))
        self.history = history
        let catalog = try await TwoOrganizations.releases()
        model = DashboardModel(connections: connections, history: history, releases: { catalog })
    }

    var connections: ConnectionsModel { model.connections }

    func tracked(_ connection: Connection, _ name: String = iPads) throws -> TrackedBlueprint {
        let all = TrackedBlueprintList.load(from: defaults)
        return try #require(all.first { $0.connectionID == connection.id && $0.blueprintName == name })
    }
}

/// Waits until `condition` holds (the model follows the connections on its own task); fails after 20 seconds.
@MainActor
func eventually(_ what: Comment, _ condition: () -> Bool) async {
    for _ in 0..<2_000 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Never happened: \(what)")
}

/// Every suite of several connections, one test at a time: each reads up
/// to four mock organizations, which is enough load on its own.
@Suite("Several connections", .serialized)
@MainActor
struct SeveralConnectionsTests {}

extension SeveralConnectionsTests {
@Suite("Several connections, step 1: one connection in view works as before", .serialized)
@MainActor
struct OneConnectionUnchangedTests {
    @Test("Only the connection in use’s Blueprints are listed and read, from its own Jamf; another’s can’t be read")
    func onlyInUse() async throws {
        let setup = try await SeveralConnectionsSetup("one-in-use")
        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        #expect(model.trackedBlueprints.map(\.id) == [ownA.id])
        #expect(model.connectionIDsInView == [setup.a.id])
        #expect(model.tracked(ownB.id) == nil)

        await model.refresh(ownA.id)
        #expect(model.errors[ownA.id] == nil)
        let result = try #require(model.results[ownA.id])
        #expect(result.devices.count > 0)
        #expect(!setup.organizations.requests(to: TwoOrganizations.hostA).isEmpty)
        #expect(setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
        #expect(model.snapshots(ownA.id).count == 1)

        // a Blueprint of a connection not in view: nothing is read
        await model.refresh(ownB.id)
        #expect(model.results[ownB.id] == nil)
        #expect(setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
    }

    @Test("A switch of connection leaves nothing of the one before and goes back to the Overview")
    func switchClears() async throws {
        let setup = try await SeveralConnectionsSetup("one-switch")
        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        await model.refresh(ownA.id)
        #expect(model.results[ownA.id] != nil)
        model.selection = .blueprint(ownA.id)

        setup.connections.activeID = setup.b.id
        await eventually("the results of the connection before are gone") { model.results.isEmpty }
        #expect(model.selection == .overview)
        #expect(model.errors.isEmpty)
        #expect(model.snapshots(ownA.id).isEmpty)
        #expect(model.trackedBlueprints.map(\.id) == [ownB.id])

        await model.refresh(ownB.id)
        #expect(model.results[ownB.id] != nil)
        #expect(!setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)

        // and back: the history of the first is loaded again, nothing of the second stays
        setup.connections.activeID = setup.a.id
        await eventually("the history of the first is back") { model.snapshots(ownA.id).count == 1 }
        #expect(model.results.isEmpty)
        #expect(model.snapshots(ownB.id).isEmpty)
    }

    @Test("A read going on during a switch is stopped and its result dropped, never saved")
    func switchDropsRunningRead() async throws {
        let setup = try await SeveralConnectionsSetup("one-running")
        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        setup.organizations.setDelay(0.3, for: TwoOrganizations.hostA)
        let read = Task { await model.refresh(ownA.id) }
        await eventually("the read started") { model.refreshing.contains(ownA.id) }
        setup.connections.activeID = setup.b.id
        await read.value
        #expect(model.results[ownA.id] == nil)
        #expect(setup.history.entries(for: ownA.id).isEmpty)
        #expect(!model.refreshing.contains(ownA.id))
    }

    @Test("A rename keeps what was read; another environment drops it")
    func renameKeepsEnvironmentDrops() async throws {
        let setup = try await SeveralConnectionsSetup("one-rename")
        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        await model.refresh(ownA.id)
        var record = try #require(setup.connections.saved.record(id: setup.a.id))
        record.connection.name = "Organization A, renamed"
        try setup.connections.saved.save(record)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(model.results[ownA.id] != nil)

        record.connection.environmentID = UUID().uuidString.lowercased()
        try setup.connections.saved.save(record)
        await eventually("the results are dropped") { model.results[ownA.id] == nil }
    }

    @Test("Each connection’s own server time zone and Jamf Pro web address; the old calls answer for the connection in use")
    func perConnectionSettings() async throws {
        let setup = try await SeveralConnectionsSetup("one-settings")
        let connections = setup.connections
        var a = try #require(connections.saved.record(id: setup.a.id))
        a.serverTimeZone = "Europe/Brussels"
        a.connection.jamfProWebURL = "https://a.example.invalid"
        try connections.saved.save(a)
        var b = try #require(connections.saved.record(id: setup.b.id))
        b.connection.jamfProWebURL = "https://b.example.invalid"
        try connections.saved.save(b)

        #expect(connections.serverTimeZone(for: setup.a.id).identifier == "Europe/Brussels")
        #expect(connections.serverTimeZone(for: setup.b.id).secondsFromGMT() == 0)
        #expect(connections.serverTimeZone.identifier == "Europe/Brussels")
        #expect(connections.jamfProWebAddress(for: setup.b.id) == "https://b.example.invalid")
        #expect(connections.jamfProWebAddress == "https://a.example.invalid")

        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        await model.refresh(ownA.id)
        let devices = try #require(model.results[ownA.id]?.devices)
        #expect(model.pages(of: devices, in: ownA.id).allSatisfy { $0.host() == "a.example.invalid" })
        #expect(model.pages(of: devices, in: ownA.id) == model.pages(of: devices))
        // a Blueprint not in view has no pages
        #expect(model.pages(of: devices, in: try setup.tracked(setup.b).id).isEmpty)
        // only the connection in view gets a client
        #expect(try connections.client(for: setup.a.id) != nil)
        #expect(try connections.client(for: setup.b.id) == nil)
    }

    @Test("Without the tests’ own session, a saved connection is still refused under tests: nothing reaches a server")
    func stillRefused() async throws {
        let setup = try await SeveralConnectionsSetup("one-refused")
        setup.connections.testSession = nil
        let ownA = try setup.tracked(setup.a)
        await setup.model.refresh(ownA.id)
        #expect(setup.model.results[ownA.id] == nil)
        #expect(setup.model.errors[ownA.id] != nil)
        #expect(setup.organizations.mock.requests.isEmpty)
    }

    @Test("The first reads read the connection in use’s Blueprints only, one after another")
    func firstReads() async throws {
        let setup = try await SeveralConnectionsSetup("one-first", tracked: [(0, SeveralConnectionsSetup.iPads), (0, SeveralConnectionsSetup.macs),
                                                                        (1, SeveralConnectionsSetup.iPads)])
        let model = setup.model
        model.readFirstTime()
        await eventually("both of A are read") { model.results.count == 2 && !model.isReadingAll }
        #expect(Set(model.results.keys) == Set(model.trackedBlueprints.map(\.id)))
        #expect(setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
    }
}

@Suite("Several connections: changing the view during the first reads", .serialized)
@MainActor
struct FirstReadsChangeTests {
    @Test("Choosing All Connections while the connection in use is first read: it carries on, nothing is Stopped, the other is read")
    func allDuringFirstReads() async throws {
        let setup = try await SeveralConnectionsSetup("first-then-all", tracked: [(0, SeveralConnectionsSetup.iPads),
                                                                               (0, SeveralConnectionsSetup.macs),
                                                                               (1, SeveralConnectionsSetup.iPads)])
        let model = setup.model
        setup.organizations.setDelay(0.3, for: TwoOrganizations.hostA)
        model.readFirstTime()
        await eventually("A is being read") { model.isReading(connection: setup.a.id) }
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { model.connectionIDsInView.count == 2 }
        model.readFirstTime()
        let all = TrackedBlueprintList.load(from: setup.defaults).map(\.id)
        await eventually("every Blueprint is read") { all.allSatisfy { model.results[$0] != nil } && !model.isReadingAll }
        #expect(all.allSatisfy { model.errors[$0] == nil }, "no Blueprint was stopped")
    }

    @Test("Refresh All that finds the first reads going reads every Blueprint of the connection again")
    func refreshAllAfterFirstReads() async throws {
        let setup = try await SeveralConnectionsSetup("first-then-refresh", tracked: [(0, SeveralConnectionsSetup.iPads),
                                                                                   (0, SeveralConnectionsSetup.macs)])
        let model = setup.model
        setup.organizations.setDelay(0.2, for: TwoOrganizations.hostA)
        model.readFirstTime()
        await eventually("A is being read") { model.isReading(connection: setup.a.id) }
        await model.refreshAll()
        let ids = model.trackedBlueprints.map(\.id)
        #expect(ids.allSatisfy { model.results[$0] != nil && model.errors[$0] == nil })
        // each Blueprint was read twice: once by the first reads, once by Refresh All
        await eventually("reads ended") { !model.isReadingAll }
        #expect(ids.allSatisfy { model.snapshots($0).count >= 2 })
    }
}

@Suite("Several connections, step 2: All Connections", .serialized)
@MainActor
struct AllConnectionsTests {
    @Test("All Connections needs two connections, isn’t saved, and leaves the connection in use as it was")
    func choice() async throws {
        let setup = try await SeveralConnectionsSetup("all-choice")
        let connections = setup.connections
        #expect(connections.allChoice.title == "All Connections")
        #expect(connections.role().all === connections.allChoice)
        let keysBefore = Set(connections.defaults.dictionaryRepresentation().keys)
        connections.allChoice.isChosen = true
        #expect(connections.usesAll)
        #expect(connections.connectionsInView.map(\.id) == [setup.a.id, setup.b.id])
        #expect(connections.activeID == setup.a.id)
        #expect(connections.defaults.string(forKey: ConnectionsModel.activeKey) == setup.a.id.uuidString)
        // nothing saved for it
        #expect(Set(connections.defaults.dictionaryRepresentation().keys) == keysBefore)

        // with one connection left, it isn’t in effect
        try connections.saved.delete(id: setup.b.id)
        #expect(!connections.usesAll)
        #expect(connections.connectionsInView.map(\.id) == [setup.a.id])
    }

    @Test("Every connection’s Blueprints, each read from its own Jamf; same Blueprint, separate results and history")
    func readsEach() async throws {
        let setup = try await SeveralConnectionsSetup("all-reads")
        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        setup.connections.allChoice.isChosen = true
        await eventually("both connections in view") { model.showsSeveralConnections }
        #expect(model.trackedBlueprints.map(\.id) == [ownA.id, ownB.id])
        #expect(model.trackedBlueprints(of: setup.b.id).map(\.id) == [ownB.id])
        #expect(model.connectionName(of: ownB.id) == "Organization B")
        // the same Blueprint ID on both, tracked on each
        #expect(model.isTracked(blueprintID: ownA.blueprintID, connectionID: setup.a.id))
        #expect(model.isTracked(blueprintID: ownA.blueprintID, connectionID: setup.b.id))

        await model.refresh(ownA.id)
        let readA = setup.organizations.requests(to: TwoOrganizations.hostB).count
        #expect(readA == 0)
        await model.refresh(ownB.id)
        #expect(model.results[ownA.id] != nil && model.results[ownB.id] != nil)
        #expect(!setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
        #expect(setup.history.entries(for: ownA.id).count == 1)
        #expect(setup.history.entries(for: ownB.id).count == 1)

        // the summaries add up per connection, never across
        let summary = model.summary(of: setup.a.id)
        let counts = try #require(model.results[ownA.id]?.counts)
        #expect(summary.blueprints == 1 && summary.onTarget == counts[.onTarget] && summary.updatable == counts.updatable)
        #expect(model.acrossConnections.hasPrefix("2 connections · "))
    }

    @Test("Leaving All for one of its connections keeps what was read for it and its open Blueprint; the other’s goes")
    func backToOne() async throws {
        let setup = try await SeveralConnectionsSetup("all-back")
        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { model.showsSeveralConnections }
        await model.refresh(ownA.id)
        await model.refresh(ownB.id)
        model.selection = .blueprint(ownA.id)

        // choosing Organization A in the picker: All ends, A stays in use
        setup.connections.allChoice.isChosen = false
        await eventually("only A in view") { !model.showsSeveralConnections }
        await eventually("B’s results are gone") { model.results[ownB.id] == nil }
        #expect(model.results[ownA.id] != nil)
        #expect(model.selection == .blueprint(ownA.id))
    }

    @Test("Track a Blueprint on another connection in view; a Blueprint already tracked there isn’t added twice")
    func trackOnConnection() async throws {
        let setup = try await SeveralConnectionsSetup("all-track", tracked: [(0, SeveralConnectionsSetup.iPads)])
        let model = setup.model
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { model.showsSeveralConnections }
        let id = TwoOrganizations.outside(DemoSoftwareUpdate.macBlueprintID)
        model.add(TrackedBlueprint(connectionID: setup.b.id, blueprintID: id, blueprintName: SeveralConnectionsSetup.macs))
        #expect(model.trackedBlueprints(of: setup.b.id).map(\.blueprintName) == [SeveralConnectionsSetup.macs])
        model.add(TrackedBlueprint(connectionID: setup.b.id, blueprintID: id, blueprintName: SeveralConnectionsSetup.macs))
        #expect(model.trackedBlueprints(of: setup.b.id).count == 1)
        // a connection not in view: nothing is added
        let other = UUID()
        model.add(TrackedBlueprint(connectionID: other, blueprintID: id, blueprintName: "Elsewhere"))
        #expect(TrackedBlueprintList.load(from: setup.defaults).allSatisfy { $0.connectionID != other })
        // saved under the same key, with its own connection
        #expect(TrackedBlueprintList.load(from: setup.defaults).contains { $0.connectionID == setup.b.id && $0.blueprintID == id })
    }

    @Test("The section line: Blueprints, on target, past the deadline, failures; the line across counts Blueprints needing attention")
    func summaryText() {
        let none = ConnectionSummary([])
        #expect(none.line == "No tracked Blueprints")
        let unread = ConnectionSummary([.init(), .init()])
        #expect(unread.line == "2 Blueprints · not read yet")
        let failed = ConnectionSummary([.init(failed: true)])
        #expect(failed.line == "1 Blueprint · not read yet · 1 refresh failed")
        #expect(ConnectionSummary.across([none, unread], unreadable: 0) == "2 connections · no Blueprint needs attention")
        #expect(ConnectionSummary.across([failed, unread], unreadable: 1) == "2 connections · no Blueprint needs attention · 1 connection couldn’t be read")
    }
}

@Suite("Several connections, step 3: one connection failing or slow", .serialized)
@MainActor
struct ConnectionFailuresTests {
    private func all(_ setup: SeveralConnectionsSetup) async {
        setup.connections.allChoice.isChosen = true
        await eventually("every connection in view") { setup.model.connectionIDsInView.count == 2 + setup.extras.count }
    }

    @Test("A connection that refuses: its section says why with Try Again; the other is read; Try Again reads it")
    func refusing() async throws {
        let setup = try await SeveralConnectionsSetup("fail-refusing")
        let model = setup.model
        await all(setup)
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        setup.organizations.setRefusing(true, for: TwoOrganizations.hostB)
        await model.refreshAll()
        #expect(model.results[ownA.id] != nil)
        #expect(model.connectionErrors[setup.a.id] == nil)
        #expect(model.results[ownB.id] == nil)
        #expect(model.connectionErrors[setup.b.id] != nil)
        #expect(model.acrossConnections.contains("1 connection couldn’t be read"))
        #expect(model.summary(of: setup.b.id).line.contains("1 refresh failed"))

        setup.organizations.setRefusing(false, for: TwoOrganizations.hostB)
        // Try Again: its Blueprints, and its content caches, whose sweep failed too
        model.retry(connection: setup.b.id)
        await eventually("B is read") { model.results[ownB.id] != nil && !model.isReading(connection: setup.b.id)
                                        && model.connectionFailure(setup.b.id) == nil }
        #expect(model.connectionErrors[setup.b.id] == nil)
        #expect(!model.acrossConnections.contains("couldn’t be read"))
    }

    @Test("A slow connection doesn’t hold up the other; its own Stop ends it and keeps the other’s results")
    func slow() async throws {
        let setup = try await SeveralConnectionsSetup("fail-slow")
        let model = setup.model
        await all(setup)
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        setup.organizations.setDelay(1, for: TwoOrganizations.hostB)
        model.startRefreshAll()
        await eventually("A is read while B still reads") { model.results[ownA.id] != nil }
        #expect(model.isReading(connection: setup.b.id))
        #expect(model.connectionProgress[setup.b.id]?.total == 1)

        model.stopRefresh(connection: setup.b.id)
        await eventually("B stopped") { !model.isReading(connection: setup.b.id) }
        #expect(model.errors[ownB.id] == DashboardModel.stopped)
        #expect(model.results[ownA.id] != nil)
        // a stop isn’t a connection that couldn’t be read
        #expect(model.connectionErrors[setup.b.id] == nil)
        await eventually("Refresh All has ended") { !model.isReadingAll }
    }

    @Test("At most three connections are read at a time; every one is read")
    func threeAtATime() async throws {
        let extra = [TwoOrganizations.connection("Organization C", host: TwoOrganizations.hostC),
                     TwoOrganizations.connection("Organization D", host: TwoOrganizations.hostD)]
        let setup = try await SeveralConnectionsSetup("fail-three", extra: extra)
        let model = setup.model
        await all(setup)
        for host in [TwoOrganizations.hostA, TwoOrganizations.hostB, TwoOrganizations.hostC, TwoOrganizations.hostD] {
            setup.organizations.setDelay(0.2, for: host)
        }
        model.startRefreshAll()
        var most = 0
        for _ in 0..<3_000 {
            most = max(most, model.connectionProgress.count)
            if !model.isReadingAll { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(most == DashboardModel.connectionsAtATime)
        #expect(model.trackedBlueprints.allSatisfy { model.results[$0.id] != nil })
    }

    @Test("Stop Refresh on the Overview stops every connection")
    func stopAll() async throws {
        let setup = try await SeveralConnectionsSetup("fail-stop-all")
        let model = setup.model
        await all(setup)
        setup.organizations.setDelay(1, for: TwoOrganizations.hostA)
        setup.organizations.setDelay(1, for: TwoOrganizations.hostB)
        model.startRefreshAll()
        await eventually("both are read") { model.connectionProgress.count == 2 }
        model.stopReadingAll()
        await eventually("nothing is read any more") { !model.isReadingAll && model.connectionProgress.isEmpty }
        #expect(model.results.isEmpty)
    }

    @Test("Two connections to the same Jamf Pro: both shown, the second says which it shares")
    func sameJamfPro() async throws {
        var twin = TwoOrganizations.connection("Organization A, second API client", host: TwoOrganizations.hostA)
        let setup = try await SeveralConnectionsSetup("fail-twin", extra: [])
        twin.environmentID = setup.a.environmentID
        try setup.connections.saved.save(AppConnection(connection: twin), secrets: [.main: "secret"])
        setup.connections.allChoice.isChosen = true
        await eventually("three in view") { setup.model.connectionIDsInView.count == 3 }
        #expect(setup.model.sameJamfPro(as: twin.id) == "Organization A")
        #expect(setup.model.sameJamfPro(as: setup.a.id) == nil)
        #expect(setup.model.sameJamfPro(as: setup.b.id) == nil)
    }
}

@Suite("Several connections, step 4: automatic refresh, menu bar, notifications", .serialized)
@MainActor
struct AutomationAcrossConnectionsTests {
    @Test("The choice is saved under autoRefreshConnections; the connection in use by default, anything else reads as it")
    func saved() async throws {
        let setup = try await SeveralConnectionsSetup("auto-saved")
        let connections = setup.connections
        #expect(!connections.readsEveryConnection)
        connections.readsEveryConnection = true
        #expect(connections.defaults.string(forKey: "autoRefreshConnections") == "every")
        #expect(ConnectionsModel.preview(defaults: connections.defaults).readsEveryConnection)
        connections.defaults.set("something else", forKey: "autoRefreshConnections")
        #expect(!ConnectionsModel.preview(defaults: connections.defaults).readsEveryConnection)
    }

    @Test("By default automatic refresh reads the connection in use only, as before")
    func inUseOnly() async throws {
        let setup = try await SeveralConnectionsSetup("auto-in-use")
        let automation = AutoRefresh(model: setup.model, defaults: setup.defaults)
        await automation.runOnce()
        #expect(setup.model.results[try setup.tracked(setup.a).id] != nil)
        #expect(setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
        #expect(automation.lastError == nil)
    }

    @Test("Every connection: also those the window doesn’t show, each in its history; a failure names its connection")
    func every() async throws {
        let setup = try await SeveralConnectionsSetup("auto-every")
        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        setup.connections.readsEveryConnection = true
        await eventually("B is held") { model.connectionIDsHeld == [setup.a.id, setup.b.id] }
        // the window still shows the connection in use only
        #expect(model.trackedBlueprints.map(\.id) == [ownA.id])
        #expect(model.heldBlueprints.map(\.id) == [ownA.id, ownB.id])

        let automation = AutoRefresh(model: model, defaults: setup.defaults)
        await automation.runOnce()
        #expect(model.results[ownA.id] != nil && model.results[ownB.id] != nil)
        #expect(setup.history.entries(for: ownB.id).count == 1)
        #expect(automation.lastError == nil)

        setup.organizations.setRefusing(true, for: TwoOrganizations.hostB)
        await automation.runOnce()
        let error = try #require(automation.lastError)
        #expect(error.hasPrefix("Organization B – \(SeveralConnectionsSetup.iPads): "))
        #expect(!error.contains("Organization A"))
        // the earlier result stays
        #expect(model.results[ownB.id] != nil)
    }

    @Test("Every connection: a switch of the window keeps what was read for the others; the menu bar item lists them by connection")
    func keepsOnSwitch() async throws {
        let setup = try await SeveralConnectionsSetup("auto-switch")
        let model = setup.model
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        setup.connections.readsEveryConnection = true
        await eventually("B is held") { model.connectionIDsHeld.count == 2 }
        await model.read(connections: model.connectionIDsHeld)
        setup.connections.activeID = setup.b.id
        await eventually("the window shows B") { model.trackedBlueprints.map(\.id) == [ownB.id] }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(model.results[ownA.id] != nil && model.results[ownB.id] != nil)
        #expect(model.trackedBlueprints(of: setup.a.id).map(\.id) == [ownA.id])

        // the menu bar item opens A’s Blueprint: the window switches to A and shows it
        model.show(trackedID: ownA.id)
        await eventually("A’s Blueprint is open") { model.selection == .blueprint(ownA.id) }
        #expect(setup.connections.activeID == setup.a.id)

        // turned off again: only the window’s connection stays
        setup.connections.readsEveryConnection = false
        await eventually("B is dropped") { model.results[ownB.id] == nil }
        #expect(model.results[ownA.id] != nil)
    }

    @Test("Refresh All in the menu bar item reads every connection it shows")
    func menuBarRefreshAll() async throws {
        let setup = try await SeveralConnectionsSetup("auto-menu")
        let model = setup.model
        setup.connections.readsEveryConnection = true
        await eventually("B is held") { model.connectionIDsHeld.count == 2 }
        model.startRefreshAll(everyHeld: true)
        await eventually("both are read") { model.heldBlueprints.allSatisfy { model.results[$0.id] != nil } && !model.isReadingAll }
        #expect(!setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
    }

    @Test("With two connections saved, a notification names its connection; with one, it doesn’t")
    func notificationSubtitle() async throws {
        let setup = try await SeveralConnectionsSetup("auto-notify")
        let ownA = try setup.tracked(setup.a)
        // a refresh, then the same saved again with nobody on target, as the refresh before
        await setup.model.refresh(ownA.id)
        var before = try #require(setup.model.newestSaved(ownA.id))
        for index in before.devices.indices { before.devices[index].category = .failed }
        before.date = Date()
        try setup.history.save(before, for: ownA.id)

        func refreshed(_ name: String) async throws -> RefreshNotice? {
            let model = DashboardModel(connections: setup.connections, history: setup.history,
                                       releases: { try await TwoOrganizations.releases() })
            await model.notifier.setRule(NotificationRule(shareLevel: 1), for: ownA.id, demo: false)
            await model.refresh(ownA.id)
            return model.notifier.posted.last
        }
        let two = try #require(try await refreshed("two"))
        #expect(two.title == SeveralConnectionsSetup.iPads)
        #expect(two.subtitle == "Organization A")

        before.date = Date()
        try setup.history.save(before, for: ownA.id)
        try setup.connections.saved.delete(id: setup.b.id)
        let one = try #require(try await refreshed("one"))
        #expect(one.subtitle == nil)
    }
}

@Suite("Several connections, step 5: PDF report and Find a Device")
@MainActor
struct ReportsAndSearchTests {
    private func allRead(_ name: String) async throws -> SeveralConnectionsSetup {
        let setup = try await SeveralConnectionsSetup(name, tracked: [(0, SeveralConnectionsSetup.iPads), (1, SeveralConnectionsSetup.macs)])
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { setup.model.showsSeveralConnections }
        await setup.model.refreshAll()
        return setup
    }

    private func text(_ data: Data) throws -> (text: String, title: String?) {
        let document = try #require(PDFDocument(data: data))
        return (document.string ?? "", document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)
    }

    @Test("A connection’s report: its Blueprints only, its name in the title and the file name")
    func perConnection() async throws {
        let setup = try await allRead("pdf-one")
        let model = setup.model
        let (text, title) = try text(await model.reportPDF(connection: setup.a.id))
        #expect(title == "Software Update Dashboard Report — Organization A")
        #expect(text.contains(SeveralConnectionsSetup.iPads))
        #expect(!text.contains(SeveralConnectionsSetup.macs))
        #expect(!text.contains("Organization B"))
        let day = Date()
        #expect(model.reportName(connection: setup.b.id, day: day) == "Organization B Report \(day.formatted(.iso8601.year().month().day())).pdf")
    }

    @Test("The combined report says on its first page that it covers several organizations, lists them, and names each Blueprint’s")
    func combined() async throws {
        let setup = try await allRead("pdf-combined")
        let model = setup.model
        let document = try #require(PDFDocument(data: await model.combinedReportPDF()))
        let title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
        #expect(title == "Software Update Dashboard Report — All Connections")
        let first = try #require(document.page(at: 0)?.string)
        #expect(first.contains("This report covers 2 organizations"))
        #expect(first.contains("Organization A") && first.contains("Organization B"))
        // each Blueprint page names its connection
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }
        let macPage = try #require(pages.first { $0.contains(SeveralConnectionsSetup.macs) && $0.contains("Refresh of") })
        #expect(macPage.contains("Organization B"))
        #expect(model.combinedReportName().hasPrefix("All Connections Report "))
    }

    @Test("One PDF per connection: one file each, under its own name; nothing is overwritten")
    func filesPerConnection() async throws {
        let setup = try await allRead("pdf-files")
        let folder = TestFiles.folder("reports")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let day = Date()
        let first = await setup.model.writeConnectionReports(to: folder, created: day).written
        #expect(first.map(\.lastPathComponent) == [setup.model.reportName(connection: setup.a.id, day: day),
                                                    setup.model.reportName(connection: setup.b.id, day: day)])
        let again = await setup.model.writeConnectionReports(to: folder, created: day).written
        #expect(again.allSatisfy { $0.lastPathComponent.hasSuffix(" 2.pdf") })
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 4)
        #expect(DashboardModel.fileName("A/B: C Report", day: day, demo: false).hasPrefix("A-B- C Report "))
    }

    @Test("With one connection the report keeps its names; with All Connections a Blueprint’s report names its connection")
    func oneConnectionNames() async throws {
        let setup = try await SeveralConnectionsSetup("pdf-names")
        let ownA = try setup.tracked(setup.a)
        await setup.model.refresh(ownA.id)
        #expect(setup.model.reportName(nil).hasPrefix("All Blueprints Report "))
        let (single, title) = try text(await setup.model.reportPDF([ownA.id]))
        #expect(title == "Software Update Dashboard Report")
        #expect(!single.contains("Organization A"))
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { setup.model.showsSeveralConnections }
        let (several, severalTitle) = try text(await setup.model.reportPDF([ownA.id]))
        #expect(several.contains("Organization A"))
        // the Blueprint’s connection in the title and the file name, so two organizations’ “iPad Update” stay apart
        #expect(severalTitle == "Software Update Dashboard Report — Organization A")
        #expect(setup.model.reportName(ownA.id).hasPrefix("Organization A – \(SeveralConnectionsSetup.iPads) Report "))
        // a demo connection’s name says Demo once
        let day = Date()
        #expect(DashboardModel.fileName("Contoso (Demo) Report", day: day, demo: true) == "Contoso (Demo) Report \(day.formatted(.iso8601.year().month().day())).pdf")
        #expect(ReportPDF.title(demo: true, connection: "Contoso (Demo)") == "Software Update Dashboard Report — Contoso (Demo)")
        #expect(ReportPDF.title(demo: true) == "Software Update Dashboard Report — Demo")
    }

    @Test("Find a Device across connections names each match’s connection; the same serial in two organizations is listed for each")
    func searchAcross() async throws {
        let setup = try await SeveralConnectionsSetup("find-across")
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { setup.model.showsSeveralConnections }
        await setup.model.refreshAll()
        let serial = try #require(setup.model.results[try setup.tracked(setup.a).id]?.devices.first?.serial)
        let matches = DeviceSearch.matches(serial, in: setup.model.searchSources())
        #expect(Set(matches.compactMap(\.connectionName)) == ["Organization A", "Organization B"])
    }

    @Test("With one connection and nothing found, Search All Connections reads the others’ saved refreshes; a match opens in its connection")
    func searchOthers() async throws {
        let setup = try await SeveralConnectionsSetup("find-others")
        let model = setup.model
        let ownB = try setup.tracked(setup.b)
        // B read once with All Connections, then only A in the window
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { model.showsSeveralConnections }
        await model.refresh(ownB.id)
        setup.connections.allChoice.isChosen = false
        await eventually("only A") { !model.showsSeveralConnections }
        let serial = try #require(setup.history.latest(for: ownB.id)?.devices.first?.serial)

        #expect(model.searchSources().allSatisfy { $0.tracked.connectionID == setup.a.id })
        #expect(model.canSearchOtherConnections)
        let others = await model.otherConnectionsSources()
        let match = try #require(DeviceSearch.matches(serial, in: others).first)
        #expect(match.connectionName == "Organization B")

        model.show(match)
        await eventually("B’s Blueprint is open") { model.selection == .blueprint(ownB.id) }
        #expect(setup.connections.activeID == setup.b.id)
        #expect(model.deviceToShow?.tracked == ownB.id)
    }
}

@Suite("Several connections, step 6: Content Caches per connection")
@MainActor
struct CachesPerConnectionTests {
    @Test("With one connection, its caches are the connection in use’s, as before")
    func oneConnection() async throws {
        let setup = try await SeveralConnectionsSetup("caches-one")
        let model = setup.model
        #expect(model.cachesModel(for: setup.a.id) === model.caches)
        #expect(model.connectionCaches.isEmpty)
        await model.sweepCaches(of: model.connectionIDsInView)
        #expect(model.caches.latest != nil)
        #expect(setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
    }

    @Test("All Connections: each connection’s caches on their own, each read from its own Jamf; the count adds up")
    func each() async throws {
        let setup = try await SeveralConnectionsSetup("caches-each")
        let model = setup.model
        setup.connections.allChoice.isChosen = true
        await eventually("B’s caches are made") { model.connectionCaches[setup.b.id] != nil }
        let a = model.cachesModel(for: setup.a.id)
        let b = model.cachesModel(for: setup.b.id)
        #expect(a !== b && a === model.caches)
        #expect(b.targetID == setup.b.id)
        let problems = await model.sweepCaches(of: model.connectionIDsInView)
        #expect(problems.isEmpty)
        let found = try #require(a.latest?.caches.count)
        #expect(found > 0)
        #expect(b.latest?.caches.count == found)
        #expect(model.cacheCount == 2 * found)
        #expect(!setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
    }

    @Test("A connection whose caches can’t be read is named; the other’s are read")
    func failing() async throws {
        let setup = try await SeveralConnectionsSetup("caches-fail")
        let model = setup.model
        setup.connections.allChoice.isChosen = true
        await eventually("B’s caches are made") { model.connectionCaches[setup.b.id] != nil }
        setup.organizations.setRefusing(true, for: TwoOrganizations.hostB)
        let problems = await model.sweepCaches(of: model.connectionIDsInView)
        #expect(problems.count == 1)
        #expect(problems.first?.hasPrefix("Organization B – Content caches: ") == true)
        #expect(model.caches.latest != nil)
    }

    @Test("Leaving All Connections drops the other connection’s caches and keeps the connection in use’s")
    func backToOne() async throws {
        let setup = try await SeveralConnectionsSetup("caches-back")
        let model = setup.model
        setup.connections.allChoice.isChosen = true
        await eventually("B’s caches are made") { model.connectionCaches[setup.b.id] != nil }
        await model.sweepCaches(of: model.connectionIDsInView)
        setup.connections.allChoice.isChosen = false
        await eventually("B’s caches are gone") { model.connectionCaches.isEmpty }
        #expect(model.caches.latest != nil)
    }

    @Test("Automatic refresh with every connection sweeps every connection’s caches after their Blueprints")
    func automatic() async throws {
        let setup = try await SeveralConnectionsSetup("caches-auto")
        let model = setup.model
        setup.connections.readsEveryConnection = true
        await eventually("B’s caches are made") { model.connectionCaches[setup.b.id] != nil }
        let automation = AutoRefresh(model: model, defaults: setup.defaults)
        await automation.runOnce()
        #expect(automation.lastError == nil)
        #expect(model.cachesModel(for: setup.a.id).latest != nil)
        #expect(model.cachesModel(for: setup.b.id).latest != nil)
    }
}

@Suite("Several connections: which connection is missing")
@MainActor
struct MissingConnectionTests {
    static let blueprintMissing = "The connection for this Blueprint was removed or isn’t complete. Check Settings › Connections."

    @Test("A Blueprint whose own connection has no secret says so, while another connection is in use and is read")
    func blueprintConnectionIncomplete() async throws {
        let setup = try await SeveralConnectionsSetup("missing-secret")
        // B saved again without its secret
        try setup.connections.saved.delete(id: setup.b.id)
        try setup.connections.saved.save(AppConnection(connection: setup.b))
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { setup.model.showsSeveralConnections }
        let ownA = try setup.tracked(setup.a)
        let ownB = try setup.tracked(setup.b)
        await setup.model.refreshAll()
        #expect(setup.model.errors[ownB.id] == Self.blueprintMissing)
        #expect(setup.model.connectionErrors[setup.b.id] == Self.blueprintMissing)
        #expect(setup.model.results[ownA.id] != nil && setup.model.errors[ownA.id] == nil)
        #expect(setup.organizations.requests(to: TwoOrganizations.hostB).isEmpty)
    }

    @Test("A device whose connection was removed names that; with none given and no connection in use, “No connection in use.”")
    func device() async throws {
        let setup = try await SeveralConnectionsSetup("missing-device")
        let removed = UUID()
        do {
            _ = try await setup.model.statusItems(managementID: "MGMT-1", isComputer: true, connectionID: removed)
            Issue.record("No error for a removed connection")
        } catch {
            #expect(error.localizedDescription == "The connection for this device was removed or isn’t complete. Check Settings › Connections.")
        }

        // no connection at all: the connection in use is meant, and there is none
        let empty = DashboardModel(connections: ConnectionsModel.preview(defaults: TestFiles.defaults("missing-none")),
                                   history: StatusHistory(folder: TestFiles.folder("missing-none")))
        do {
            _ = try await empty.statusItems(managementID: "MGMT-1", isComputer: true)
            Issue.record("No error without a connection in use")
        } catch {
            #expect(error.localizedDescription == "No connection in use.")
        }
    }

    @Test("Another connection’s content caches name what is missing; the connection in use’s keep “No connection in use.”")
    func caches() async throws {
        let setup = try await SeveralConnectionsSetup("missing-caches")
        let other = CachesModel(connections: setup.connections, connectionID: UUID())
        await other.sweep()
        #expect(other.error == "The connection for these content caches was removed or isn’t complete. Check Settings › Connections.")
        #expect(ConnectionsModel.noConnectionInUse == "No connection in use.")
    }
}

@Suite("Deadline per Time Zone: targets named, rows merged, a long table over several PDF pages")
@MainActor
struct DeadlineTableTests {
    static let zones = ["Europe/Brussels", "Europe/Paris", "Europe/London", "Europe/Berlin", "Europe/Madrid", "Europe/Rome",
                        "Europe/Lisbon", "Europe/Dublin", "Europe/Vienna", "Europe/Oslo", "Europe/Helsinki", "Europe/Athens",
                        "America/New_York", "America/Chicago", "America/Denver", "America/Los_Angeles", "America/Sao_Paulo",
                        "Asia/Tokyo", "Asia/Singapore", "Asia/Dubai", "Australia/Sydney", "Africa/Johannesburg"]

    /// A made-up Blueprint of 22 devices, each in its own time zone, half on target 27.1 and half on 26.7.4.
    private func manyZones() async throws -> (tracked: TrackedBlueprint, saved: HistorySnapshot) {
        let setup = try await SeveralConnectionsSetup("zones", tracked: [(0, SeveralConnectionsSetup.iPads), (0, SeveralConnectionsSetup.macs)])
        await setup.model.refreshAll()
        let devices = setup.model.trackedBlueprints.flatMap { setup.model.results[$0.id]?.devices ?? [] }
        try #require(devices.count >= Self.zones.count)
        var shown = Array(devices.prefix(Self.zones.count))
        for index in shown.indices {
            shown[index].timeZone = Self.zones[index]
            shown[index].targetVersion = index.isMultiple(of: 2) ? "27.1" : "26.7.4"
            shown[index].deadlineLocal = index.isMultiple(of: 2) ? "2026-12-20T23:59:00" : "2026-12-27T23:59:00"
            shown[index].deadlineDate = nil
        }
        let tracked = try setup.tracked(setup.a)
        return (tracked, HistorySnapshot(date: Date(), target: "Minor updates", devices: shown, scope: []))
    }

    @Test("A Blueprint with two targets: every row names its target, one row per zone")
    func targetsNamed() async throws {
        let (tracked, saved) = try await manyZones()
        let result = ReportPDF.Part.result(saved, tracked: tracked)
        let rows = DeadlineRows.rows(result.zones, devices: result.devices)
        #expect(rows.count == Self.zones.count)
        #expect(rows.allSatisfy { $0.target == "27.1" || $0.target == "26.7.4" })
        #expect(Set(rows.map(\.label)) == Set(Self.zones))
    }

    @Test("Rows with the same time zone, target and deadline are one row; one target only: named zones show none, as before")
    func merged() {
        let local = "2026-12-20T23:59:00"
        let zones = [DeadlineZone(zone: "Europe/Brussels", localDeadline: local, deviceCount: 2),
                     DeadlineZone(zone: "Europe/Brussels", localDeadline: local, deviceCount: 3),
                     DeadlineZone(zone: "Asia/Tokyo", localDeadline: local, deviceCount: 1)]
        var device = Sample.classify(Sample.iPad("1"), nil)
        device.timeZone = "Europe/Brussels"
        device.targetVersion = "27.1"
        device.deadlineLocal = local
        device.deadlineDate = nil
        let rows = DeadlineRows.rows(zones, devices: [device])
        #expect(rows.count == 2)
        #expect(rows[0].label == "Europe/Brussels" && rows[0].deviceCount == 5)
        // a single target: a named zone’s row shows no target, as before
        #expect(rows[0].target == nil && rows[0].title == "Europe/Brussels")
    }

    private func text(_ data: Data) throws -> String {
        try #require(PDFDocument(data: data)?.string)
    }

    @Test("The PDF: a table that goes on over the next page, every row with its target, in a connection’s and the combined report")
    func pdf() async throws {
        let (tracked, saved) = try await manyZones()
        let part = ReportPDF.Part(tracked: tracked, result: nil, saved: saved, snapshots: [])
        let single = try text(await ReportPDF.make([part], demo: false, connection: "Organization A"))
        let combined = try text(await ReportPDF.makeCombined([ReportPDF.Organization(name: "Organization A", line: "1 Blueprint", parts: [part])],
                                                             demo: false))
        for document in [single, combined] {
            #expect(document.contains("Deadline per Time Zone (continued)"))
            #expect(document.components(separatedBy: "Time zone and target").count - 1 == 2)
            for zone in Self.zones { #expect(document.contains(zone), "\(zone)") }
        }
        // the table on its own: every row names its target (beside the two headers)
        let table = try text(await ReportPDF.render(ReportPDF.deadlineBlocks(ReportPDF.Part.result(saved, tracked: tracked)).map { ($0, false) },
                                                    title: "Table"))
        #expect(table.components(separatedBy: "target").count - 1 == Self.zones.count + 2)
    }
}

@Suite("A connection that can’t sign in, without tracked Blueprints")
@MainActor
struct UnreadableConnectionTests {
    /// Organizations A and B as usual, and C, saved with no tracked Blueprint, on a host that refuses everything.
    private func withC(_ name: String) async throws -> (SeveralConnectionsSetup, Connection) {
        let setup = try await SeveralConnectionsSetup(name, tracked: [(0, SeveralConnectionsSetup.iPads), (1, SeveralConnectionsSetup.macs)])
        let c = TwoOrganizations.connection("Organization C", host: TwoOrganizations.hostC)
        try setup.connections.saved.save(AppConnection(connection: c), secrets: [.main: "wrong-secret"])
        setup.organizations.setRefusing(true, for: TwoOrganizations.hostC)
        setup.connections.allChoice.isChosen = true
        await eventually("three in view") { setup.model.connectionIDsInView.count == 3 && setup.model.connectionCaches[c.id] != nil }
        return (setup, c)
    }

    @Test("Its failed content cache read shows in its section and counts in the line across; Try Again reads it")
    func failureShown() async throws {
        let (setup, c) = try await withC("unreadable-section")
        let model = setup.model
        await model.refreshAll()
        #expect(model.summary(of: c.id).line == "No tracked Blueprints")
        let failure = try #require(model.connectionFailure(c.id))
        #expect(!failure.isEmpty)
        #expect(model.connectionFailure(setup.a.id) == nil && model.connectionFailure(setup.b.id) == nil)
        #expect(model.acrossConnections.contains("1 connection couldn’t be read"))

        setup.organizations.setRefusing(false, for: TwoOrganizations.hostC)
        model.retry(connection: c.id)
        await eventually("C is read") { model.connectionFailure(c.id) == nil && !model.cachesModel(for: c.id).isSweeping }
        #expect(!model.acrossConnections.contains("couldn’t be read"))
    }

    @Test("A refused sign-in: the same plain text on the Overview, in Content Caches and on a Blueprint, the app’s hint once")
    func refusedSignIn() async throws {
        let (setup, c) = try await withC("unreadable-sign-in")
        setup.organizations.setRefusing(false, for: TwoOrganizations.hostC)
        setup.organizations.setSignInRefused(true, for: TwoOrganizations.hostC)
        setup.organizations.setSignInRefused(true, for: TwoOrganizations.hostB)
        let model = setup.model
        await model.refreshAll()
        await model.cachesModel(for: c.id).sweep()
        await model.cachesModel(for: setup.b.id).sweep()
        let expected = """
            Sign-in failed: the client ID or secret isn’t accepted.
            Check the client ID, client secret and region. Jamf Account integrations expire after six months.
            Change them in Settings › Connections.
            """
        let ownB = try setup.tracked(setup.b, SeveralConnectionsSetup.macs)
        #expect(model.connectionFailure(c.id) == expected)
        #expect(model.cachesModel(for: c.id).error == expected)
        #expect(model.connectionFailure(setup.b.id) == expected)
        #expect(model.cachesModel(for: setup.b.id).error == expected)
        #expect(model.errors[ownB.id] == expected)
        #expect(!expected.contains("HTTP") && !expected.contains("unauthorized_client"))
        // the technical detail is in the activity log, never the secret
        let notes = setup.connections.activityLog.entries.filter { $0.category == "Sign-in" && $0.isWarning }.map(\.note)
        #expect(notes.contains { $0?.hasPrefix("Sign-in failed: HTTP 401 Unauthorized") == true && $0?.contains("unauthorized_client") == true })
        #expect(!notes.contains { $0?.contains("wrong-secret") == true || $0?.contains("secret-b") == true })
    }

    @Test("The section’s line says what couldn’t be read: the Blueprints, or only the content caches")
    func failureLines() async throws {
        let (setup, c) = try await withC("unreadable-lines")
        let model = setup.model
        await model.cachesModel(for: c.id).sweep()
        #expect(model.connectionFailureLine(c.id)?.hasPrefix("The content caches couldn’t be read: ") == true)
        setup.organizations.setRefusing(true, for: TwoOrganizations.hostB)
        await model.refreshAll()
        #expect(model.connectionFailureLine(setup.b.id)?.hasPrefix("Couldn’t be read: ") == true)
        // one of its Blueprints read again from its own page: the connection can be read
        setup.organizations.setRefusing(false, for: TwoOrganizations.hostB)
        await model.refresh(try setup.tracked(setup.b, SeveralConnectionsSetup.macs).id)
        #expect(model.connectionErrors[setup.b.id] == nil)
    }

    @Test("A stopped sweep isn’t a failure")
    func stopIsNoFailure() async throws {
        let (setup, c) = try await withC("unreadable-stop")
        setup.organizations.setRefusing(false, for: TwoOrganizations.hostC)
        setup.organizations.setDelay(1, for: TwoOrganizations.hostC)
        let caches = setup.model.cachesModel(for: c.id)
        let sweep = Task { await caches.sweep() }
        await eventually("sweeping") { caches.isSweeping }
        caches.stop()
        await sweep.value
        #expect(caches.error == DashboardModel.stopped)
        #expect(setup.model.connectionFailure(c.id) == nil)
    }

    @Test("The combined PDF lists a connection without tracked Blueprints on its first page only, with no page of its own")
    func combinedPDF() async throws {
        let (setup, _) = try await withC("unreadable-pdf")
        await setup.model.refreshAll()
        let document = try #require(PDFDocument(data: await setup.model.combinedReportPDF()))
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }
        #expect(pages.first?.contains("This report covers 3 organizations") == true)
        #expect(pages.first?.contains("Organization C") == true)
        #expect(pages.dropFirst().allSatisfy { !$0.contains("Organization C") })
        #expect(pages.dropFirst().contains { $0.contains("Organization B") })
    }
}
}
