import Foundation
import JTKit
import Observation
import SwiftUI

/// The saved Jamf Platform API connections, the one in use, demo mode, and
/// the read-only clients the app reads through.
///
/// Read only by construction: every client allows GET (and HEAD) only; the
/// sign-in is the token provider’s own request. Nothing is ever written to
/// Jamf.
@MainActor
@Observable
final class ConnectionsModel {
    nonisolated static let keychainService = "be.jordythery.softwareupdatedashboard.jamf"
    nonisolated static let connectionsKey = "connections"
    nonisolated static let activeKey = "activeConnectionID"
    nonisolated static let demoModeKey = "demoMode"
    /// What automatic refresh and the menu bar item read: `every` saved
    /// connection, or (anything else) the connection in use.
    nonisolated static let autoRefreshConnectionsKey = "autoRefreshConnections"
    /// The Platform API permissions the app asks for, all read only.
    nonisolated static let permissions = [
        JamfPlatform.Permission.blueprintsRead, JamfPlatform.Permission.devicesRead,
        JamfPlatform.Permission.deviceGroupsRead, JamfPlatform.Permission.declarationsRead,
    ]

    let saved: ConnectionStore<AppConnection>
    let activityLog: ActivityLog
    let demo: DemoMode
    /// When the demo servers started: Demo Mode’s content cache history is measured from it.
    let demoStarted = Date()
    let demoChoice: DemoConnectionChoice
    /// “All Connections” in the picker and the Connection menu: for this
    /// session only, never saved (JTKit’s `AllConnectionsChoice`).
    let allChoice = AllConnectionsChoice(title: "All Connections")
    let waits = RequestWaits()

    /// The connection chosen in the picker; remembered across launches.
    var activeID: UUID? {
        didSet { defaults.set(activeID?.uuidString, forKey: Self.activeKey) }
    }

    /// Settings › Automation: automatic refresh and the menu bar item read
    /// every connection, also those the window doesn’t show; otherwise what
    /// the window shows (the connection in use, or All Connections).
    /// Saved under `autoRefreshConnections`.
    var readsEveryConnection: Bool {
        didSet { defaults.set(readsEveryConnection ? "every" : "inUse", forKey: Self.autoRefreshConnectionsKey) }
    }

    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private let session: URLSession

    init(saved: ConnectionStore<AppConnection>, defaults: UserDefaults, activityLog: ActivityLog, demo: DemoMode,
         holdsSavedConnections: Bool) {
        self.saved = saved
        self.defaults = defaults
        self.activityLog = activityLog
        self.demo = demo
        // two demo organizations, so “All Connections (Demo)” can be chosen
        demoChoice = DemoConnectionChoice(mode: demo, connections: [.demoJamfPlatform, .demoJamfPlatformEurope])
        readsEveryConnection = defaults.string(forKey: Self.autoRefreshConnectionsKey) == "every"
        // Under tests the saved connections are never reached: every request
        // for them, sign-in and Test Connection included, is refused and
        // written down for the release check (demo connections are unaffected).
        session = TestRun.isActive && holdsSavedConnections
            ? TestRun.refusingSession(log: .savedConnections, message: UnderTest.refusal) : Self.jamfSession
        let remembered = defaults.string(forKey: Self.activeKey).flatMap(UUID.init(uuidString:))
        activeID = remembered.flatMap { saved.record(id: $0) != nil ? $0 : nil } ?? saved.records.first?.id
        // the sample devices mid-update and the content caches, on the demo Platform API only
        DemoSoftwareUpdate.Organization.contoso.install(on: demo.jamfPlatformServer, now: demoStarted)
        DemoSoftwareUpdate.Organization.contosoEurope.install(on: demo.jamfPlatformEuropeServer, now: demoStarted)
    }

    /// The model for this launch: the saved connections and Keychain; as the
    /// unit-test host or in a sandbox run (UI tests), an empty list in
    /// throwaway settings and secrets in memory; under the live-check switch,
    /// the release check’s connections (JTKit).
    static func forLaunch(activityLog: ActivityLog) -> ConnectionsModel {
        let isTestHost = TestRun.isUnitTestHost
        let isSandbox = DemoMode.isSandboxLaunch
        let defaults: UserDefaults = isTestHost ? UnderTest.emptiedDefaults(domain: UnderTest.unitTestHostDomain)
            : isSandbox ? DemoMode.sandboxDefaults() : .standard
        let secrets: any SecretStore = isTestHost || isSandbox
            ? SandboxSecretStore()
            : KeychainSecretStore(service: keychainService, label: "Software Update Dashboard")
        let list = ConnectionStore<AppConnection>(
            storage: UserDefaultsConnectionStorage(key: connectionsKey, defaults: defaults),
            secrets: [.main: SecretLocation(store: secrets)],
            log: { activityLog.recordAction($0, isWarning: true) },
            // under the live-check switch: the run’s connections, in memory
            liveRecord: { AppConnection(connection: $0) })
        return ConnectionsModel(saved: list, defaults: defaults, activityLog: activityLog,
                                demo: DemoMode(key: demoModeKey, defaults: defaults),
                                holdsSavedConnections: !(isTestHost || isSandbox || LiveLaunch.isSwitched))
    }

    /// A model for previews and tests: nothing saved, no Keychain. The
    /// shared domain is for Xcode previews only: every test passes its own
    /// throwaway `defaults` (`TestFiles.defaults`), as tests run in parallel.
    static func preview(activityLog: ActivityLog? = nil, defaults given: UserDefaults? = nil) -> ConnectionsModel {
        let activityLog = activityLog ?? ActivityLog()
        let defaults = given ?? UnderTest.emptiedDefaults(domain: "be.jordythery.softwareupdatedashboard.preview")
        let list = ConnectionStore<AppConnection>(storage: InMemoryConnectionStorage(),
                                                   secrets: [.main: SecretLocation(store: SandboxSecretStore())])
        return ConnectionsModel(saved: list, defaults: defaults, activityLog: activityLog,
                                demo: DemoMode(key: demoModeKey, defaults: defaults), holdsSavedConnections: false)
    }

    nonisolated static let jamfSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    // MARK: The connection in use

    func role() -> ConnectionRole {
        .active(selection: Binding(get: { self.activeID }, set: { self.activeID = $0 }), all: allChoice, demo: demoChoice)
    }

    /// “All Connections” is in effect: chosen, with two or more connections
    /// (the demo ones in Demo Mode).
    var usesAll: Bool {
        demoChoice.isActive ? demoChoice.usesAll : allChoice.isInEffect(connectionCount: saved.records.count)
    }

    /// The demo connection when demo mode is on, else the chosen saved one.
    var connectionInUse: Connection? {
        if demoChoice.isActive { return demoChoice.selected }
        return activeRecord?.connection
    }

    var activeRecord: AppConnection? {
        activeID.flatMap { saved.record(id: $0) }
    }

    // MARK: The connections in view

    /// The connections the dashboard shows: every saved one, in their order,
    /// with “All Connections”; otherwise the connection in use (the demo ones
    /// in Demo Mode).
    var connectionsInView: [Connection] {
        if demoChoice.isActive { return demoChoice.inUse }
        if usesAll { return saved.records.map(\.connection) }
        return activeRecord.map { [$0.connection] } ?? []
    }

    /// A connection in view by its ID; nil for any other.
    func connectionInView(id: UUID) -> Connection? {
        connectionsInView.first { $0.id == id }
    }

    /// The connections the dashboard holds: those in view, and with
    /// `readsEveryConnection` every other one too (read by automatic refresh
    /// and shown in the menu bar item, not in the window).
    var connectionsHeld: [Connection] {
        guard readsEveryConnection else { return connectionsInView }
        return demoChoice.isActive ? demoChoice.connections : saved.records.map(\.connection)
    }

    /// A connection held by its ID; nil for any other.
    func connectionHeld(id: UUID) -> Connection? {
        connectionsHeld.first { $0.id == id }
    }

    /// Changes whenever a connection held does, or the connections held.
    var heldKey: String {
        let keys = connectionsHeld.map(key(for:))
        return keys.isEmpty ? "none" : keys.joined(separator: "|")
    }

    private func isDemoConnection(_ id: UUID) -> Bool {
        demoChoice.isActive && demoChoice.connections.contains { $0.id == id }
    }

    /// What says which tenant a connection reads (the region, environment,
    /// host and API client), never its name, so a rename keeps every result.
    func key(for connection: Connection) -> String {
        let tenant = [connection.region.rawValue, connection.environmentID, connection.hostOverride, connection.clientID]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return ([connection.id.uuidString] + tenant + ["\(demoChoice.isActive)"]).joined(separator: " ")
    }

    /// Which Jamf Pro a connection reads (region, environment and host),
    /// whatever its API client: two connections with the same read the same devices.
    nonisolated static func tenant(of connection: Connection) -> String {
        [connection.region.rawValue, connection.environmentID, connection.hostOverride]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.joined(separator: " ")
    }

    /// The key of a connection held; nil for any other.
    func key(forID id: UUID) -> String? {
        connectionHeld(id: id).map(key(for:))
    }

    /// Changes whenever a connection in view does, or the connections in view.
    var viewKey: String {
        let keys = connectionsInView.map(key(for:))
        return keys.isEmpty ? "none" : keys.joined(separator: "|")
    }

    /// The time zone Jamf Pro writes status item times in.
    var serverTimeZone: TimeZone {
        connectionInUse.map { serverTimeZone(for: $0.id) } ?? .gmt
    }

    /// The time zone a connection’s Jamf Pro writes status item times in.
    func serverTimeZone(for id: UUID) -> TimeZone {
        // the Demo Situation sets Contoso’s; Contoso Europe’s stays UTC
        if isDemoConnection(id) {
            let zone = id == Connection.demoJamfPlatform.id ? demoServerTimeZone : nil
            return TimeZone(identifier: zone ?? "UTC") ?? .gmt
        }
        return saved.record(id: id)?.timeZone ?? .gmt
    }

    /// Demo Mode’s server time zone, set by the “Server Time Zone Set Wrong”
    /// Demo Situation; nil: UTC, as the demo writes status times. In memory only.
    var demoServerTimeZone: String? {
        didSet { if demoServerTimeZone == nil { demoServerTimeZoneLooksWrong = false } }
    }
    private(set) var demoServerTimeZoneLooksWrong = false

    /// Server time zones a refresh in this session found looking wrong, per
    /// saved connection: the setting it found it with (`ServerTimeZoneCheck`).
    /// In memory only; the setting itself is never changed here.
    private(set) var serverTimeZoneWarnings: [UUID: String] = [:]

    /// After a refresh of the connection in use: remembers or forgets that
    /// its server time zone looks wrong.
    func noteServerTimeZone(looksWrong: Bool) {
        guard let id = connectionInUse?.id else { return }
        noteServerTimeZone(looksWrong: looksWrong, for: id)
    }

    /// After a refresh of a connection’s Blueprint: remembers or forgets
    /// that its server time zone looks wrong.
    func noteServerTimeZone(looksWrong: Bool, for id: UUID) {
        if isDemoConnection(id) {
            // the Demo Situation is Contoso’s only
            if id == Connection.demoJamfPlatform.id { demoServerTimeZoneLooksWrong = looksWrong && demoServerTimeZone != nil }
            return
        }
        guard let record = saved.record(id: id) else { return }
        serverTimeZoneWarnings[record.id] = looksWrong ? record.serverTimeZone : nil
    }

    /// What the Connections tab says for a saved connection: only while its
    /// saved setting is still the one the refresh found looking wrong. The
    /// editor’s unsaved change doesn’t count, so the warning stays until Save.
    func serverTimeZoneWarning(forID id: UUID) -> String? {
        guard let zone = serverTimeZoneWarnings[id], zone == saved.record(id: id)?.serverTimeZone else { return nil }
        return ServerTimeZoneCheck.warning(zone: zone)
    }

    /// The connection in use has a server time zone that looks wrong: the
    /// Blueprint’s dashboard says so too. In Demo Mode only in the “Server
    /// Time Zone Set Wrong” Demo Situation.
    var serverTimeZoneLooksWrong: Bool {
        guard let id = connectionInUse?.id else { return false }
        return serverTimeZoneLooksWrong(for: id)
    }

    /// A connection’s server time zone looks wrong.
    func serverTimeZoneLooksWrong(for id: UUID) -> Bool {
        if isDemoConnection(id) { return id == Connection.demoJamfPlatform.id && demoServerTimeZoneLooksWrong }
        return serverTimeZoneWarning(forID: id) != nil
    }

    /// The dashboard’s line for it.
    static let serverTimeZoneLine = "The Jamf Pro server time zone in Settings › Connections looks wrong."


    /// The Jamf Pro web address of the connection in use, for Open in Jamf
    /// Pro; Demo Mode’s names no real server. Nil when none is set.
    var jamfProWebAddress: String? {
        connectionInUse.flatMap { jamfProWebAddress(for: $0.id) }
    }

    /// A connection’s Jamf Pro web address; nil when none is set.
    func jamfProWebAddress(for id: UUID) -> String? {
        if isDemoConnection(id) { return JamfProPages.demoAddress }
        let address = saved.record(id: id)?.connection.jamfProWebURL.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return address.isEmpty ? nil : address
    }

    /// Changes whenever the connection in use does, so views read again
    /// (`key(for:)`: never its name, so a rename keeps every result).
    var inUseKey: String {
        connectionInUse.map(key(for:)) ?? "none"
    }

    // MARK: Clients

    /// A read-only client for the connection in use; nil without one.
    func client() throws -> JamfPlatform.Client? {
        guard let id = connectionInUse?.id else { return nil }
        return try client(for: id)
    }

    /// A read-only client for a connection held; nil for any other.
    func client(for id: UUID) throws -> JamfPlatform.Client? {
        guard let connection = connectionHeld(id: id) else { return nil }
        if isDemoConnection(id) {
            guard let source = demo.source(for: connection) else { return nil }
            let recorder = RequestRecorder(session: source.session, log: activityLog, service: connection.service.displayName,
                                           connection: connection.name, waits: waits)
            return try JamfPlatform.Client(connection: source.connection, secret: source.secret, recorder: recorder,
                                           permits: Self.permits, maxConcurrent: Self.maxConcurrent, rateLimit: Self.rateLimit)
        }
        guard let record = saved.record(id: id) else { return nil }
        return try client(for: record, typedSecret: nil)
    }

    /// A client for a Blueprint’s, device’s or caches’ own connection
    /// (`what`: “this Blueprint”): when that connection was removed or has no
    /// saved secret, says so, never “No connection in use.” (another one may
    /// well be in use). A Keychain that refuses keeps its own message.
    func client(for id: UUID, missing what: String) throws -> JamfPlatform.Client {
        do {
            if let client = try client(for: id) { return client }
        } catch is MissingSecretError {
            throw RefreshError(Self.missingConnection(what))
        }
        throw RefreshError(Self.missingConnection(what))
    }

    /// “The connection for this Blueprint was removed or isn’t complete. …”
    nonisolated static func missingConnection(_ what: String) -> String {
        "The connection for \(what) was removed or isn’t complete. Check Settings › Connections."
    }

    /// A read’s failure as the app shows it, the same on every screen: JTKit’s
    /// text, and for a refused sign-in (JTKit’s plain sentence, “Sign-in
    /// failed: the client ID or secret isn’t accepted.”) the app’s hint once,
    /// saying where to change them. The technical detail is in the activity log.
    nonisolated static func failureText(_ error: any Error) -> String {
        guard let error = error as? JamfPlatform.APIError, case let .signIn(status, _, _) = error.kind,
              status == 400 || status == 401 else { return error.localizedDescription }
        // after JTKit’s hint (“Check the client ID, client secret and region. …”), as its next step
        let text = error.message()
        return text.contains(signInHint) ? text : text + "\n" + signInHint
    }

    /// The app’s hint under a refused sign-in.
    nonisolated static let signInHint = "Change them in Settings › Connections."

    /// What is said where the connection in use is meant and there is none.
    nonisolated static let noConnectionInUse = "No connection in use."

    /// Unit tests only: the session saved connections are read through
    /// instead of the one that refuses them (JTKit’s `MockServer`).
    @ObservationIgnored var testSession: URLSession?

    /// Apple’s release data, on the demo network in demo mode. No User-Agent of
    /// its own: JTKit’s names the app and its version, as Jamf’s guidelines ask.
    func appleReleases() -> AppleReleases.Client {
        if demoChoice.isActive, let connection = demoChoice.selected, let source = demo.source(for: connection) {
            return AppleReleases.Client(recorder: RequestRecorder(session: source.session, log: activityLog, service: "Apple release data"),
                                        sofaURL: DemoAppleReleaseServer.sofaURL,
                                        gdmfURL: DemoAppleReleaseServer.gdmfURL)
        }
        let session = TestRun.isActive && !LiveLaunch.isSwitched
            ? TestRun.refusingSession(log: .savedConnections, message: UnderTest.refusal) : Self.jamfSession
        return AppleReleases.Client(recorder: RequestRecorder(session: session, log: activityLog, service: "Apple release data"))
    }

    /// GET and HEAD only: the app never changes anything in Jamf.
    nonisolated static let permits: @Sendable (HTTPRequest) -> Bool = { $0.isRead }

    /// The Platform API’s limits for this app: 16 requests at a time (a refresh
    /// reads a Blueprint’s declaration report pages at once, within this) and
    /// 100 a second.
    nonisolated static let maxConcurrent = 16
    nonisolated static let rateLimit = RateLimit(requests: 100, per: 1, explanation: "The Jamf Platform API allows about 100 requests a second")

    private func client(for record: AppConnection, typedSecret: String?) throws -> JamfPlatform.Client {
        let secret = try typedSecret ?? saved.requiredSecret(for: record.connection)
        let recorder = RequestRecorder(session: (TestRun.isActive ? testSession : nil) ?? session, log: activityLog, service: record.connection.service.displayName,
                                       connection: record.connection.name, waits: waits)
        return try JamfPlatform.Client(connection: record.connection, secret: { secret }, recorder: recorder,
                                       permits: Self.permits, maxConcurrent: Self.maxConcurrent, rateLimit: Self.rateLimit)
    }

    // MARK: Settings

    static func newRecord(_ service: ConnectionService) -> AppConnection {
        AppConnection(connection: Connection(name: "New Connection", service: .jamfPlatform, region: .eu))
    }

    /// The read permissions the app can’t work without: Test Connection
    /// checks each of them. The README’s Permissions table lists them as
    /// required (`ReadmePermissionsTests`).
    nonisolated static let requiredChecks: [JamfPlatform.PermissionCheck] = [.blueprintsRead, .deviceGroupsRead, .devicesRead]

    /// The read permissions whose absence only leaves a part out: without
    /// declarations:read, a refresh runs without Blueprint health and the
    /// declaration reports. It has no list to try, so Test Connection
    /// doesn’t check it; the first Inspect does.
    nonisolated static let optionalPermissions: [String] = [JamfPlatform.Permission.declarationsRead]

    /// Signs in and checks each read permission the app can’t work without.
    func testConnection(_ record: AppConnection, typed: [ConnectionSecretKind: String]) async throws -> String {
        let typedSecret = typed[.main].flatMap { $0.isEmpty ? nil : $0 }
        let client = try client(for: record, typedSecret: typedSecret)
        return try await client.testConnection(checks: Self.requiredChecks) {
            let groups = try await client.mobileDeviceGroups().count + client.computerGroups().count
            return "\(groups) Jamf Pro \(groups == 1 ? "group" : "groups")"
        }
    }

    func connectionWasDeleted(_ record: AppConnection) {
        if activeID == record.id { activeID = saved.records.first?.id }
        lastDeleted = DeletedConnection(id: record.id, name: record.connection.name)
    }

    /// A connection deleted in Settings › Connections, so the Connections
    /// tab can ask whether to delete its data on this Mac too. In memory only.
    struct DeletedConnection: Equatable, Identifiable {
        let id: UUID
        let name: String
    }

    var lastDeleted: DeletedConnection?
}
