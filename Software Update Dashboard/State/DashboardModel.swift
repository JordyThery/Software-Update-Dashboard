import Accessibility
import AppKit
import Foundation
import JTKit
import Observation

/// What Demo Mode shows besides its sample data, picked in the Blueprint
/// menu: situations the sample data alone never gets into. In memory only.
enum DemoSituation: String, CaseIterable, Identifiable {
    case sampleData = "Sample Data"
    case appleDataUnreachable = "Apple’s Release Data Unreachable"
    case unreadableList = "Saved List Unreadable"
    /// The demo connection reads status times in Europe/Amsterdam although
    /// they are written in UTC: the dashboard says the setting looks wrong.
    case serverTimeZoneWrong = "Server Time Zone Set Wrong"
    /// Notifications for the app are turned off in System Settings: the
    /// Notifications sheet says so (Demo Mode still sends nothing).
    case notificationsOff = "Notifications Turned Off"
    /// Contoso Europe (Demo) can’t be reached: its section on the Overview
    /// fails while Contoso’s is read (best seen with All Connections).
    case oneConnectionUnreadable = "One Connection Can’t Be Read"

    var id: String { rawValue }
}

/// The tracked Blueprints of the connection in use, their latest refresh and
/// history, and Inspect.
@MainActor
@Observable
final class DashboardModel {
    enum Selection: Hashable {
        case overview
        case caches
        case blueprint(UUID)
    }

    /// A device of one tracked Blueprint: device numbers repeat across kinds
    /// (a Mac and an iPad can both be 7), so never the number alone.
    struct DeviceKey: Hashable {
        var tracked: UUID
        var device: String
        /// As Find a Device showed it, and the refresh it was found in.
        var name = ""
        var foundIn: Date?
    }

    let connections: ConnectionsModel
    /// The content caches of the connection in use (Content Caches in the sidebar).
    let caches: CachesModel
    /// The content caches of each other connection held (All Connections,
    /// or Refresh every connection); each kept in its own folder.
    private(set) var connectionCaches: [UUID: CachesModel] = [:]
    /// The connection in use `caches` was loaded for (`ConnectionsModel.inUseKey`).
    @ObservationIgnored private var cachesKey = ""
    /// Notifications per tracked Blueprint, after each refresh.
    let notifier: Notifier
    var selection: Selection? = .overview
    private(set) var results: [UUID: RefreshResult] = [:]
    private(set) var refreshing: Set<UUID> = []
    /// “12 of 40 devices”, while a Blueprint refreshes.
    private(set) var progress: [UUID: RefreshProgress] = [:]
    /// The refresh of each tracked Blueprint that is running, so Stop can
    /// end it, and the connection it reads (`ConnectionsModel.inUseKey`).
    @ObservationIgnored private var running: [UUID: Run] = [:]
    /// Tracked Blueprints changed while they were read: read once more
    /// when that read ends, so the change shows.
    @ObservationIgnored private var readAgain: Set<UUID> = []
    /// The first reads of the connection in use (`readFirstTime`): not tied
    /// to a view, so leaving the Overview never stops them.
    @ObservationIgnored private var firstReads: (key: String, token: UUID, ids: [UUID], task: Task<Void, Never>)?
    /// Refresh All started from the window or a menu (`startRefreshAll`), so Stop can end it.
    @ObservationIgnored private var refreshAllRun: (token: UUID, task: Task<Void, Never>)?
    /// The first reads or Refresh All are running: the Overview offers Stop Refresh.
    private(set) var isReadingAll = false
    /// Per connection, while its Blueprints are read one after another: “2 of 5”.
    private(set) var connectionProgress: [UUID: ConnectionProgress] = [:]
    /// Per connection, why it couldn’t be read: every Blueprint of its last
    /// run failed. Its section says so, with Try Again; the others carry on.
    private(set) var connectionErrors: [UUID: String] = [:]
    /// The run of each connection being read, so its section’s Stop can end it.
    @ObservationIgnored private var connectionRuns: [UUID: Task<[UUID], Never>] = [:]
    /// The connections whose run reads only their unread Blueprints (the first reads).
    @ObservationIgnored private var unreadOnlyRuns: Set<UUID> = []

    struct ConnectionProgress: Equatable {
        var done: Int
        var total: Int
    }

    /// Up to this many connections are read at a time; a connection’s own
    /// Blueprints are read one after another, as with one connection.
    static let connectionsAtATime = 3
    /// The Overview asked for the first reads once: after a switch of
    /// connection the model starts them again itself, once the old results are gone.
    @ObservationIgnored private var firstReadsWanted = false
    /// The connections held and in view (`followedKey`) that `followConnection`
    /// has caught up with; nil before it starts.
    @ObservationIgnored private var followedKeyHandled: String?
    private(set) var errors: [UUID: String] = [:]
    private(set) var inspections: [DeviceKey: InspectResult] = [:]
    private(set) var inspecting: Set<DeviceKey> = []
    /// Why the last Inspect of a tracked Blueprint stopped, per tracked Blueprint.
    private(set) var inspectErrors: [UUID: String] = [:]
    /// “8 of 120”, while Inspect runs for a tracked Blueprint.
    private(set) var inspectProgress: [UUID: (done: Int, total: Int)] = [:]
    /// The Inspect of each tracked Blueprint that is running, so Stop can end it.
    @ObservationIgnored private var inspectRuns: [UUID: Run] = [:]
    /// The saved tracked Blueprints couldn’t be read: where they were copied.
    /// Nothing is saved over them until the app is restarted with a readable list.
    private(set) var unreadableTrackedCopy: String?
    /// Demo Mode’s situation; always sample data outside Demo Mode.
    private(set) var demoSituation: DemoSituation = .sampleData
    /// The history in memory (`snapshots`, `newestSaved`), and per Blueprint
    /// the refresh saved before this session’s latest, for the summary.
    private(set) var historyEntries: [UUID: [HistoryEntry]] = [:]
    private var newestSnapshots: [UUID: HistorySnapshot] = [:]
    private var previousSnapshots: [UUID: HistorySnapshot] = [:]
    /// How the latest refresh of this session counts (`RefreshStanding`):
    /// one that isn’t complete is shown, never saved or notified from.
    private(set) var standings: [UUID: RefreshStanding] = [:]
    /// The devices of the last complete refresh of this session: what the
    /// next refresh is compared with for notifications (else the history’s
    /// newest). A refresh that isn’t complete never takes its place.
    @ObservationIgnored private var baselines: [UUID: [DeviceStatus]] = [:]
    /// When each device was last inspected, by its key (shown in its detail).
    private(set) var inspectedAt: [DeviceKey: Date] = [:]
    /// Jamf Pro pages waiting for a yes: more than `JamfProPages.askAbove` at once.
    var pagesToConfirm: [URL]?
    /// Demo Mode: the pages that would have opened, shown instead.
    var demoPages: [URL]?
    /// Opens a page in the browser; tests replace it.
    @ObservationIgnored var openPage: (URL) -> Void = { NSWorkspace.shared.open($0) }

    @ObservationIgnored private var saved: [TrackedBlueprint]
    /// Demo mode’s two, changed in memory only.
    @ObservationIgnored private var demoTracked: [TrackedBlueprint]?
    /// Demo Blueprints removed with Stop Tracking in this demo session: they
    /// stay away when the connections held change (Settings › Automation).
    @ObservationIgnored private var demoStopped: Set<UUID> = []
    /// Demo Mode and the connections in view, as `connectionChanged` last
    /// saw them: the demo’s state starts over only when these change.
    @ObservationIgnored private var demoViewKey = ""
    @ObservationIgnored private var catalog: (key: String, value: AppleReleases.Catalog, date: Date)?
    /// Demo Mode’s first public posting dates (`FirstPostings`), in memory only.
    @ObservationIgnored private var demoFirstPostings: [String: Date] = [:]
    /// Demo Mode’s remembered reported deadlines (`ReportedDeadlines`), per tracked Blueprint, in memory only.
    @ObservationIgnored private var demoReportedDeadlines: [UUID: ReportedDeadlines] = [:]
    @ObservationIgnored private let historyOverride: StatusHistory?
    /// Where every connection’s content cache folder is (`ContentCaches`); tests replace it.
    @ObservationIgnored private let cacheFoldersOverride: URL?
    /// Where Apple’s release data comes from; tests replace it.
    @ObservationIgnored private let releasesOverride: (@Sendable () async throws -> AppleReleases.Catalog)?
    /// Changes when the list changes, so views read it again.
    private var generation = 0

    init(connections: ConnectionsModel, history: StatusHistory? = nil,
         releases: (@Sendable () async throws -> AppleReleases.Catalog)? = nil, cacheArchive: CacheArchive? = nil,
         cacheFolders: URL? = nil) {
        self.connections = connections
        cacheFoldersOverride = cacheFolders
        caches = CachesModel(connections: connections, archive: cacheArchive)
        // `caches` starts as the connection in use’s
        cachesKey = connections.inUseKey
        notifier = Notifier(defaults: connections.defaults, activityLog: connections.activityLog)
        historyOverride = history
        releasesOverride = releases
        (saved, unreadableTrackedCopy) = TrackedBlueprintList.read(from: connections.defaults)
        demoViewKey = Self.demoViewKey(connections)
        // the history into memory now and after every change of connection, also without a window open
        Task { [weak self] in await self?.followConnection() }
    }

    /// Loads the history, then waits for the connections in view to change:
    /// then starts over for those that changed (`connectionChanged`).
    private func followConnection() async {
        var key = followedKey
        followedKeyHandled = key
        var keys = keysHeld()
        await loadHistory()
        cachesKey = connections.inUseKey
        await caches.load()
        await syncConnectionCaches()
        while !Task.isCancelled {
            // a change made while loading counts too: wait only when there is none
            if followedKey == key {
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    withObservationTracking { _ = followedKey } onChange: { done.resume() }
                }
                // the change is told before it is made: read it on the next turn
                await Task.yield()
                continue
            }
            key = followedKey
            followedKeyHandled = key
            let before = keys
            keys = keysHeld()
            connectionChanged(keeping: Set(before.filter { keys[$0.key] == $0.value }.keys))
            // the new connection’s first reads, now that nothing of the old one is left
            if firstReadsWanted { readFirstTime() }
            await loadHistory()
            await caches.load()
            await syncConnectionCaches()
        }
    }

    /// Each connection held’s key (`ConnectionsModel.key(for:)`), by its ID.
    private func keysHeld() -> [UUID: String] {
        Dictionary(connections.connectionsHeld.map { ($0.id, connections.key(for: $0)) }) { first, _ in first }
    }

    /// Changes with the connections held or in view.
    private var followedKey: String { connections.heldKey + "#" + connections.viewKey }

    // MARK: Tracked Blueprints

    /// The connection in use’s ID (the demo connection’s in demo mode).
    var connectionID: UUID? { connections.connectionInUse?.id }

    /// The IDs of the connections in view, in their order.
    var connectionIDsInView: [UUID] { connections.connectionsInView.map(\.id) }

    /// The IDs of the connections held: in view, and with “Refresh every
    /// connection” every other one (`ConnectionsModel.connectionsHeld`).
    var connectionIDsHeld: [UUID] { connections.connectionsHeld.map(\.id) }

    /// The tracked Blueprints of every connection held, in the order of the
    /// connections: what automatic refresh reads and the menu bar item shows.
    var heldBlueprints: [TrackedBlueprint] {
        _ = generation
        let ids = connectionIDsHeld
        if isDemo { return demoTracked ?? ids.flatMap { TrackedBlueprintList.demo(connectionID: $0) } }
        return ids.flatMap { id in saved.filter { $0.connectionID == id } }
    }

    private var isDemo: Bool { connections.demoChoice.isActive }

    /// The tracked Blueprints of the connections in view, in the order of
    /// the connections, then as tracked.
    var trackedBlueprints: [TrackedBlueprint] {
        let ids = Set(connectionIDsInView)
        return heldBlueprints.filter { ids.contains($0.connectionID) }
    }

    /// The tracked Blueprints of one connection held.
    func trackedBlueprints(of connectionID: UUID) -> [TrackedBlueprint] {
        heldBlueprints.filter { $0.connectionID == connectionID }
    }

    /// The saved connections (Demo Mode’s own in Demo Mode).
    var savedConnectionCount: Int {
        isDemo ? connections.demoChoice.connections.count : connections.saved.records.count
    }

    /// The key of the connection a tracked Blueprint reads (“none” when it isn’t held).
    private func runKey(_ id: UUID) -> String {
        tracked(id).flatMap { connections.key(forID: $0.connectionID) } ?? "none"
    }

    func tracked(_ id: UUID) -> TrackedBlueprint? { heldBlueprints.first { $0.id == id } }

    /// Several connections are in view (“All Connections”): the dashboard
    /// groups the tracked Blueprints by connection and names it.
    var showsSeveralConnections: Bool { connectionIDsInView.count > 1 }

    /// A connection held’s name, as the picker shows it.
    func connectionName(_ id: UUID) -> String {
        connections.connectionHeld(id: id).map { ConnectionMenuText.name(of: $0) } ?? "Unknown Connection"
    }

    /// The connection in view a tracked Blueprint reads; nil when it isn’t in view.
    func connectionName(of trackedID: UUID) -> String? {
        tracked(trackedID).map { connectionName($0.connectionID) }
    }

    func isTracked(blueprintID: String) -> Bool {
        trackedBlueprints.contains { $0.blueprintID == blueprintID }
    }

    /// A Blueprint is tracked on that connection (Blueprint IDs repeat across tenants).
    func isTracked(blueprintID: String, connectionID: UUID) -> Bool {
        trackedBlueprints.contains { $0.blueprintID == blueprintID && $0.connectionID == connectionID }
    }

    func add(_ tracked: TrackedBlueprint) {
        guard !isDemo, canChangeTracked, connections.connectionInView(id: tracked.connectionID) != nil,
              !isTracked(blueprintID: tracked.blueprintID, connectionID: tracked.connectionID) else { return }
        saved.append(tracked)
        save()
        selection = .blueprint(tracked.id)
        Task { await refresh(tracked.id) }
    }

    /// Stops tracking a Blueprint and deletes its history. In Demo Mode only
    /// the demo’s list in memory and its history in the demo’s own folder.
    func remove(_ id: UUID) {
        guard canChangeTracked else { return }
        let history = history
        if isDemo {
            demoTracked = heldBlueprints.filter { $0.id != id }
            demoStopped.insert(id)
            generation += 1
        } else {
            saved.removeAll { $0.id == id }
            save()
        }
        // a read still going would save its refresh again: stop it, and
        // delete the history only once it has ended
        let read = running[id]?.task
        read?.cancel()
        readAgain.remove(id)
        stopInspect(id)
        if let history {
            Task {
                await read?.value
                await Task.detached(priority: .utility) { history.remove(id) }.value
            }
        }
        historyEntries[id] = nil
        newestSnapshots[id] = nil
        previousSnapshots[id] = nil
        standings[id] = nil
        baselines[id] = nil
        if !isDemo { notifier.remove(id) }
        demoReportedDeadlines[id] = nil
        results[id] = nil
        errors[id] = nil
        inspections = inspections.filter { $0.key.tracked != id }
        inspectedAt = inspectedAt.filter { $0.key.tracked != id }
        inspectErrors[id] = nil
        if selection == .blueprint(id) { selection = .overview }
    }

    /// Sets or removes the “Update started” date, then reads again.
    func setUpdateStarted(_ date: Date?, for id: UUID) {
        change(id) { $0.updateStarted = date }
    }

    /// Sets or removes the group to check coverage against, then reads again.
    func setCompareGroup(_ group: GroupReference?, for id: UUID) {
        change(id) { $0.compareGroup = group }
    }

    /// Stop Comparing and Remove Update Start (and their redo): the change,
    /// with Edit › Undo putting the value it replaced back.
    func setCompareGroup(_ group: GroupReference?, for id: UUID, undoManager: UndoManager?, actionName: String) {
        guard canChangeTracked, let old = tracked(id).map(\.compareGroup) else { return }
        setCompareGroup(group, for: id)
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.setCompareGroup(old, for: id, undoManager: undoManager, actionName: actionName)
            }
        }
        undoManager?.setActionName(actionName)
    }

    func setUpdateStarted(_ date: Date?, for id: UUID, undoManager: UndoManager?, actionName: String) {
        guard canChangeTracked, let old = tracked(id).map(\.updateStarted) else { return }
        setUpdateStarted(date, for: id)
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated {
                model.setUpdateStarted(old, for: id, undoManager: undoManager, actionName: actionName)
            }
        }
        undoManager?.setActionName(actionName)
    }

    private func change(_ id: UUID, _ edit: (inout TrackedBlueprint) -> Void) {
        guard canChangeTracked else { return }
        if isDemo {
            var list = heldBlueprints
            guard let index = list.firstIndex(where: { $0.id == id }) else { return }
            edit(&list[index])
            demoTracked = list
            generation += 1
        } else {
            guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
            edit(&saved[index])
            save()
        }
        // a read that is going took the Blueprint as it was: read once more after it
        if refreshing.contains(id) { readAgain.insert(id) } else { Task { await refresh(id) } }
    }

    /// The Blueprint was renamed in Jamf Pro: the saved name follows, without
    /// reading again. Not in Demo Mode, whose Blueprints keep their names.
    private func rename(_ id: UUID, to name: String) {
        guard !isDemo, let index = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[index].blueprintName = name
        save()
    }

    private func save() {
        if unreadableTrackedCopy == nil { TrackedBlueprintList.save(saved, to: connections.defaults) }
        generation += 1
    }

    /// The unreadable list’s copy as a file (a property list holding the
    /// setting under its dated name), so it can be shown in Finder; written
    /// once, never overwritten.
    func exportUnreadableCopy(to folder: URL? = nil) throws -> URL {
        let key: String, value: Any
        if isDemo {
            // a made-up copy in the demo’s own folder; the real settings stay untouched
            guard demoSituation == .unreadableList else { throw RefreshError("There is no copy of an unreadable list.") }
            (key, value) = (Self.demoUnreadableCopy, "A sample of a list that couldn’t be read")
        } else {
            guard let copy = unreadableTrackedCopy, let saved = connections.defaults.object(forKey: copy) else {
                throw RefreshError("There is no copy of an unreadable list.")
            }
            (key, value) = (copy, saved)
        }
        let folder = try folder ?? (isDemo ? connections.demo.scratchDirectory
            : FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            .appending(path: "Unreadable Copies", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(key).plist")
        if !FileManager.default.fileExists(atPath: file.path) {
            let data = try PropertyListSerialization.data(fromPropertyList: [key: value], format: .xml, options: 0)
            try data.write(to: file, options: .withoutOverwriting)
        }
        return file
    }

    /// Starts again with an empty list: the unreadable value is removed from
    /// `trackedBlueprints`, its dated copy stays, and changes are saved again.
    func startNewTrackedList() {
        if isDemo {
            guard demoSituation == .unreadableList else { return }
            demoSituation = .sampleData
            demoTracked = []
            generation += 1
            return
        }
        // only while the dated copy is still there: it’s all that’s left of the old list
        guard let copy = unreadableTrackedCopy, connections.defaults.object(forKey: copy) != nil else { return }
        unreadableTrackedCopy = nil
        saved = []
        // an empty list, saved: with no list at all the next launch would
        // move the first version’s tracked groups over again
        save()
    }

    /// Changes to the tracked Blueprints can’t be saved: the saved list couldn’t be read.
    var canChangeTracked: Bool { shownUnreadableCopy == nil }

    /// The unreadable list’s copy the banner names: the real one, or Demo
    /// Mode’s made-up one in its “Saved List Unreadable” situation.
    var shownUnreadableCopy: String? {
        if isDemo { return demoSituation == .unreadableList ? Self.demoUnreadableCopy : nil }
        return unreadableTrackedCopy
    }

    nonisolated static let demoUnreadableCopy = "\(TrackedBlueprintList.key).unreadable-demo"

    // MARK: Data of deleted connections

    /// What deleted connections left on this Mac: their tracked Blueprints
    /// (in `trackedBlueprints`, with their history folders and notification
    /// rules) and their content cache folders. Nothing of it is shown
    /// anywhere once the connection is gone.
    struct LeftoverData: Equatable {
        /// The connection just deleted, by name; nil for every removed connection.
        var connectionName: String?
        var blueprints: [TrackedBlueprint] = []
        /// History folders of tracked Blueprints no longer in the list (removed before, or left by an earlier version).
        var orphanHistories: [UUID] = []
        /// The connections whose content cache folder is still there.
        var cacheConnections: [UUID] = []
        /// Notification rules of tracked Blueprints no longer in the list.
        var orphanRules: [UUID] = []

        var isEmpty: Bool { blueprints.isEmpty && orphanHistories.isEmpty && cacheConnections.isEmpty && orphanRules.isEmpty }

        /// What is left, in words: “2 tracked Blueprints and their history, and its content caches”.
        var what: String {
            var parts: [String] = []
            if !blueprints.isEmpty {
                parts.append("\(Plural.count(blueprints.count, "tracked Blueprint")) with \(blueprints.count == 1 ? "its" : "their") history")
            }
            if !orphanHistories.isEmpty {
                parts.append("the history of \(Plural.count(orphanHistories.count, "Blueprint")) no longer tracked")
            }
            if !cacheConnections.isEmpty {
                parts.append(connectionName != nil ? "its content caches"
                             : "the content caches of \(Plural.count(cacheConnections.count, "deleted connection"))")
            }
            if parts.isEmpty, !orphanRules.isEmpty { parts.append("notification settings") }
            return ListFormatter.localizedString(byJoining: parts)
        }

        /// The question after a connection was deleted.
        var title: String {
            connectionName.map { "Also delete the data of “\($0)” on this Mac?" } ?? "Delete the data left by deleted connections on this Mac?"
        }

        var message: String {
            "Still on this Mac: \(what). The app no longer shows it. Nothing is deleted in Jamf."
        }
    }

    /// A connection was deleted in Settings › Connections: what it left on
    /// this Mac; nil when nothing, or when it can’t be told safely (the
    /// saved lists couldn’t be read).
    func leftover(ofDeleted connectionID: UUID, name: String) -> LeftoverData? {
        guard canTellLeftovers, connections.saved.record(id: connectionID) == nil else { return nil }
        var data = LeftoverData(connectionName: name)
        data.blueprints = saved.filter { $0.connectionID == connectionID }
        if let folder = cacheFolders?.appending(path: connectionID.uuidString, directoryHint: .isDirectory),
           FileManager.default.fileExists(atPath: folder.path) {
            data.cacheConnections = [connectionID]
        }
        return data.isEmpty ? nil : data
    }

    /// Everything of connections no longer saved: tracked Blueprints,
    /// history folders and notification rules of Blueprints no longer
    /// tracked, content cache folders of connections no longer saved (Settings
    /// › Connections offers to delete it). Nil when nothing, or when it can’t
    /// be told safely.
    func leftoverOfRemovedConnections() -> LeftoverData? {
        guard canTellLeftovers else { return nil }
        let savedIDs = Set(connections.saved.records.map(\.id))
        var data = LeftoverData()
        data.blueprints = saved.filter { !savedIDs.contains($0.connectionID) }
        let trackedIDs = Set(saved.map(\.id))
        let files = FileManager.default
        if let folder = savedHistory?.folder {
            data.orphanHistories = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .compactMap { UUID(uuidString: $0.lastPathComponent) }
                .filter { !trackedIDs.contains($0) }
                .sorted { $0.uuidString < $1.uuidString }
        }
        if let folder = cacheFolders {
            data.cacheConnections = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .compactMap { UUID(uuidString: $0.lastPathComponent) }
                .filter { !savedIDs.contains($0) }
                .sorted { $0.uuidString < $1.uuidString }
        }
        data.orphanRules = notifier.rules.keys.filter { !trackedIDs.contains($0) }.sorted { $0.uuidString < $1.uuidString }
        return data.isEmpty ? nil : data
    }

    /// Only when the saved connections and tracked Blueprints were read, and
    /// not under the release check’s live switch (its connections are in memory).
    private var canTellLeftovers: Bool {
        connections.saved.problem == nil && unreadableTrackedCopy == nil && !LiveLaunch.isSwitched
    }

    /// Deletes what deleted connections left (`leftover`): the tracked
    /// Blueprints from the list, their history folders, notification rules
    /// and the content cache folders. Saved connections are never touched;
    /// a Blueprint of a connection saved again meanwhile is kept.
    func deleteLeftover(_ data: LeftoverData) async {
        guard canTellLeftovers else { return }
        let savedIDs = Set(connections.saved.records.map(\.id))
        let blueprints = data.blueprints.filter { !savedIDs.contains($0.connectionID) }
        let removed = Set(blueprints.map(\.id))
        if !removed.isEmpty {
            saved.removeAll { removed.contains($0.id) }
            save()
        }
        let stillTracked = Set(saved.map(\.id))
        let histories = (blueprints.map(\.id) + data.orphanHistories).filter { !stillTracked.contains($0) }
        for id in Set(histories + data.orphanRules) where !stillTracked.contains(id) { notifier.remove(id) }
        let caches = data.cacheConnections.filter { !savedIDs.contains($0) }
        // a read of a deleted connection still going would write again: let it end first
        for id in histories { await running[id]?.task.value }
        let history = savedHistory
        let folders = cacheFolders
        await Task.detached(priority: .utility) {
            for id in histories { history?.remove(id) }
            for id in caches {
                if let folder = folders?.appending(path: id.uuidString, directoryHint: .isDirectory) {
                    try? FileManager.default.removeItem(at: folder)
                }
            }
        }.value
        connections.activityLog.recordAction("Deleted data left by deleted connections on this Mac",
                                             note: data.connectionName.map { "\($0): \(data.what)" } ?? data.what)
    }

    // MARK: Demo situations

    /// Switches Demo Mode’s situation and reads every Blueprint again, so
    /// the window shows it straight away.
    func setDemoSituation(_ situation: DemoSituation) async {
        guard isDemo, situation != demoSituation else { return }
        demoSituation = situation
        // the demo’s own release feeds fail, as Apple’s would
        connections.demo.appleReleaseServer.isUnreachable = situation == .appleDataUnreachable
        connections.demo.jamfPlatformEuropeServer.isUnreachable = situation == .oneConnectionUnreadable
        connections.demoServerTimeZone = situation == .serverTimeZoneWrong ? Self.demoWrongServerTimeZone : nil
        notifier.demoNotificationsOff = situation == .notificationsOff
        forgetReleaseData()
        generation += 1
        await refreshAll()
    }

    // MARK: History

    /// Demo mode keeps its history in its own temporary folder; the live
    /// check in its run folder; otherwise the app’s container.
    var history: StatusHistory? {
        if let historyOverride { return historyOverride }
        if isDemo {
            return StatusHistory(folder: connections.demo.scratchDirectory.appending(path: "History", directoryHint: .isDirectory))
        }
        if let folder = LiveLaunch.appFilesFolder("History") { return StatusHistory(folder: folder) }
        if TestRun.isActive { return nil }
        return (try? StatusHistory.standardFolder()).map(StatusHistory.init(folder:))
    }

    /// The saved connections’ history, also in Demo Mode (whose own
    /// history is elsewhere): what deleting a connection’s data removes from.
    private var savedHistory: StatusHistory? {
        if let historyOverride { return historyOverride }
        if let folder = LiveLaunch.appFilesFolder("History") { return StatusHistory(folder: folder) }
        if TestRun.isActive { return nil }
        return (try? StatusHistory.standardFolder()).map(StatusHistory.init(folder:))
    }

    /// The folder holding each saved connection’s content cache folder.
    private var cacheFolders: URL? {
        if let cacheFoldersOverride { return cacheFoldersOverride }
        if let folder = LiveLaunch.appFilesFolder(CacheArchive.folderName) { return folder }
        if TestRun.isActive { return nil }
        return try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appending(path: CacheArchive.folderName, directoryHint: .isDirectory)
    }

    /// Every saved refresh’s counts, oldest first, for the chart: from
    /// memory, loaded off the main thread (`loadHistory`) and kept up to date
    /// on every save. Never decodes full refreshes.
    func snapshots(_ id: UUID) -> [HistoryEntry] {
        historyEntries[id] ?? []
    }

    /// The newest saved refresh of a tracked Blueprint, with its devices:
    /// from memory, until the next save.
    func newestSaved(_ id: UUID) -> HistorySnapshot? {
        newestSnapshots[id]
    }

    /// Reads the counts and the newest refresh of every tracked Blueprint
    /// off the main thread; what a refresh of this session saved since stays.
    func loadHistory() async {
        guard let history else {
            historyEntries = [:]
            newestSnapshots = [:]
            return
        }
        let key = followedKey
        let ids = heldBlueprints.map(\.id)
        let loaded = await Task.detached(priority: .utility) {
            ids.map { id in (id, history.entries(for: id), history.latest(for: id)) }
        }.value
        guard followedKey == key else { return }
        for (id, entries, newest) in loaded where results[id] == nil {
            historyEntries[id] = entries
            newestSnapshots[id] = newest
        }
    }

    /// What a connection’s section on the Overview says: its tracked
    /// Blueprints’ latest counts, added up (`ConnectionSummary`).
    func summary(of connectionID: UUID) -> ConnectionSummary {
        ConnectionSummary(trackedBlueprints(of: connectionID).map { tracked in
            let latest = latestCounts(tracked.id)
            // the past-deadline number of the same refresh as the counts
            return ConnectionSummary.Part(counts: latest?.counts, date: latest?.date,
                                   pastDeadline: latest?.pastDeadline ?? 0,
                                   failed: errors[tracked.id].map { $0 != Self.stopped } ?? false)
        })
    }

    /// The Overview’s line across every connection in view.
    var acrossConnections: String {
        let ids = connectionIDsInView
        return ConnectionSummary.across(ids.map(summary(of:)), unreadable: ids.filter { connectionFailure($0) != nil }.count)
    }

    /// The latest counts: the refresh in this session, else the newest
    /// history. A refresh of this session that isn’t complete (status
    /// reports not read, or no devices where there were some) gives way to
    /// the newest saved one: the Overview, the sidebar and the menu bar item
    /// never show a share made from part of the devices (`isIncomplete`
    /// says so next to it). Its own dashboard shows it, with its warning.
    ///
    /// `pastDeadline` is of that same refresh, never of another one: nil
    /// when the saved refresh’s devices aren’t in memory.
    func latestCounts(_ id: UUID) -> LatestCounts? {
        Self.latest(session: results[id].map { (counts: $0.counts, date: $0.date, rule: $0.rule, pastDeadline: $0.pastDeadline) },
                    incomplete: isIncomplete(id), saved: snapshots(id).last, newestSaved: newestSaved(id))
    }

    /// A refresh’s counts as the Overview, the sidebar and the menu bar item show them.
    typealias LatestCounts = (counts: CategoryCounts, date: Date, rule: String?, pastDeadline: Int?)

    /// `latestCounts`, from its parts: this session’s refresh, whether it is
    /// incomplete, the newest entry of the history, and the newest saved
    /// refresh with its devices. Every value comes from one refresh: an
    /// incomplete refresh never lends its past-deadline number to the saved
    /// refresh’s counts.
    nonisolated static func latest(session: LatestCounts?, incomplete: Bool, saved: HistoryEntry?,
                                   newestSaved: HistorySnapshot?) -> LatestCounts? {
        func fromSaved(_ entry: HistoryEntry) -> LatestCounts {
            // the saved refresh’s own devices, when the one in memory is that refresh
            // (a date read back from its file is rounded to the millisecond)
            let past = newestSaved.flatMap { newest in
                abs(newest.date.timeIntervalSince(entry.date)) < 1 ? newest.devices.filter { $0.pastDeadline == true }.count : nil
            }
            return (entry.counts, entry.date, entry.target, past)
        }
        if let session {
            if incomplete, let saved { return fromSaved(saved) }
            return session
        }
        return saved.map(fromSaved)
    }

    /// The latest refresh of this session isn’t complete: shown, not saved, not notified from.
    func isIncomplete(_ id: UUID) -> Bool {
        standings[id].map { $0 != .complete } ?? false
    }

    /// What the Overview and the menu bar item say about an incomplete refresh; nil when complete.
    func incompleteLine(_ id: UUID) -> String? {
        switch standings[id] {
        case .statusNotRead(let count)?:
            "The last refresh couldn’t read the update status of \(Plural.count(count, "device")); "
                + (snapshots(id).isEmpty ? "refresh again" : "showing the last complete refresh")
        case .empty?:
            "The last refresh found no devices; " + (snapshots(id).isEmpty ? "refresh again" : "showing the last complete refresh")
        default: nil
        }
    }

    // MARK: Refresh

    /// Every tracked Blueprint, each connection’s one after another (up to
    /// `connectionsAtATime` connections at once), then the content caches.
    func refreshAll() async {
        await readConnections(connectionIDsInView, onlyUnread: false)
        if !Task.isCancelled { await sweepCaches(of: connectionIDsInView) }
    }

    // MARK: Content caches per connection

    /// A connection’s content caches: the connection in use’s `caches`, or
    /// its own for any other connection held. Never another connection’s:
    /// until its own is made (just after it comes into view), an empty one
    /// of its own, which `syncConnectionCaches` then keeps.
    func cachesModel(for connectionID: UUID) -> CachesModel {
        // the connection in use’s, once `caches` follows it (just after a switch it still holds the one before)
        if connectionID == connections.connectionInUse?.id && cachesKey == connections.inUseKey { return caches }
        if let made = connectionCaches[connectionID] { return made }
        if let waiting = waitingCaches[connectionID] { return waiting }
        // made outside observation: a view may ask while it draws
        let waiting = CachesModel(connections: connections, connectionID: connectionID)
        waitingCaches[connectionID] = waiting
        return waiting
    }

    /// Caches asked for before `syncConnectionCaches` made them; handed over to it.
    @ObservationIgnored private var waitingCaches: [UUID: CachesModel] = [:]

    /// Makes the caches of every connection held other than the one in use
    /// (each reads its own folder), and forgets the others.
    private func syncConnectionCaches() async {
        let inUse = connections.connectionInUse?.id
        let wanted = Set(connectionIDsHeld.filter { $0 != inUse })
        for (id, model) in connectionCaches where !wanted.contains(id) {
            model.connectionChanged()
            connectionCaches[id] = nil
        }
        for id in connectionIDsHeld where wanted.contains(id) && connectionCaches[id] == nil {
            let model = waitingCaches.removeValue(forKey: id) ?? CachesModel(connections: connections, connectionID: id)
            connectionCaches[id] = model
            await model.load()
        }
        // one asked for that isn’t held stays empty and is dropped
        for (id, model) in waitingCaches where !wanted.contains(id) {
            model.stop()
            waitingCaches[id] = nil
        }
    }

    /// One content cache sweep per connection, up to `connectionsAtATime`
    /// at a time; what went wrong, one line per connection (named when there
    /// are several).
    @discardableResult
    func sweepCaches(of given: [UUID]) async -> [String] {
        // a connection removed meanwhile isn’t swept, and says nothing
        let ids = given.filter { connections.connectionHeld(id: $0) != nil }
        var pending = ids[...]
        await withTaskGroup(of: Void.self) { group in
            var going = 0
            while !pending.isEmpty || going > 0 {
                while going < Self.connectionsAtATime, !Task.isCancelled, let id = pending.popFirst() {
                    let model = cachesModel(for: id)
                    group.addTask { await model.sweep() }
                    going += 1
                }
                guard going > 0, await group.next() != nil else { break }
                going -= 1
            }
        }
        return ids.compactMap { id in
            cachesModel(for: id).error.map { ids.count > 1 ? "\(connectionName(id)) – Content caches: \($0)" : "Content caches: \($0)" }
        }
    }

    /// The caches page’s Refresh: every connection in view.
    func startCacheSweeps() {
        Task { await sweepCaches(of: connectionIDsInView) }
    }

    /// The caches page’s Stop: every connection in view.
    func stopCacheSweeps() {
        for id in connectionIDsInView { cachesModel(for: id).stop() }
    }

    /// A sweep runs for a connection in view.
    var isSweepingCaches: Bool { connectionIDsInView.contains { cachesModel(for: $0).isSweeping } }

    /// The caches found by the last sweeps of the connections in view.
    var cacheCount: Int {
        connectionIDsInView.map { cachesModel(for: $0).latest?.caches.count ?? 0 }.reduce(0, +)
    }

    /// Reads these connections’ tracked Blueprints (automatic refresh: every
    /// connection held), up to `connectionsAtATime` at a time; the Blueprints
    /// actually read.
    @discardableResult
    func read(connections ids: [UUID]) async -> [UUID] {
        await readConnections(ids, onlyUnread: false)
    }

    /// Reads the connections in view, up to `connectionsAtATime` at a time.
    /// `onlyUnread`: the first reads, which skip a Blueprint already read
    /// or whose read was stopped.
    @discardableResult
    private func readConnections(_ ids: [UUID], onlyUnread: Bool) async -> [UUID] {
        var pending = ids.filter { !trackedBlueprints(of: $0).isEmpty }[...]
        return await withTaskGroup(of: [UUID].self) { group in
            var read: [UUID] = []
            var going = 0
            while !pending.isEmpty || going > 0 {
                while going < Self.connectionsAtATime, !Task.isCancelled, let id = pending.popFirst() {
                    group.addTask { await self.readConnection(id, onlyUnread: onlyUnread) }
                    going += 1
                }
                guard going > 0, let done = await group.next() else { break }
                read += done
                going -= 1
            }
            return read
        }
    }

    /// One connection’s Blueprints, one after another, as its own run (its
    /// section’s Stop ends it). A run already going for it is waited for
    /// instead; stopping the one that waits never stops that run, which
    /// belongs to whoever started it. A full read that found the first reads
    /// going reads the connection again once they end, as Refresh All does.
    private func readConnection(_ id: UUID, onlyUnread: Bool) async -> [UUID] {
        if let going = connectionRuns[id] {
            let wasUnreadOnly = unreadOnlyRuns.contains(id)
            let read = await going.value
            // read it ourselves when that run was stopped (e.g. by a change of view that this read
            // came after), or read only the unread Blueprints where this read wants them all
            let again = going.isCancelled || (!onlyUnread && wasUnreadOnly)
            guard again, !Task.isCancelled, connections.connectionHeld(id: id) != nil else { return read }
            if connectionRuns[id] == going {
                connectionRuns[id] = nil
                unreadOnlyRuns.remove(id)
            }
            return read + (await readConnection(id, onlyUnread: onlyUnread))
        }
        let task = Task { await self.readBlueprints(of: id, onlyUnread: onlyUnread) }
        connectionRuns[id] = task
        if onlyUnread { unreadOnlyRuns.insert(id) } else { unreadOnlyRuns.remove(id) }
        updateReadingAll()
        let read = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if connectionRuns[id] == task {
            connectionRuns[id] = nil
            unreadOnlyRuns.remove(id)
        }
        updateReadingAll()
        return read
    }

    private func readBlueprints(of id: UUID, onlyUnread: Bool) async -> [UUID] {
        guard let key = connections.key(forID: id) else { return [] }
        let list = trackedBlueprints(of: id).map(\.id)
        connectionErrors[id] = nil
        connectionProgress[id] = ConnectionProgress(done: 0, total: list.count)
        var attempted: [UUID] = []
        var failures: [String] = []
        for (index, trackedID) in list.enumerated() {
            guard !Task.isCancelled, connections.key(forID: id) == key else { break }
            if !onlyUnread || (results[trackedID] == nil && errors[trackedID] != Self.stopped) {
                await refresh(trackedID)
                attempted.append(trackedID)
                // Apple’s release data, not the connection, when it can’t be read
                if let error = errors[trackedID], error != Self.stopped, error != AppleDataUnavailable().localizedDescription {
                    failures.append(error)
                }
            }
            if connections.key(forID: id) == key { connectionProgress[id] = ConnectionProgress(done: index + 1, total: list.count) }
        }
        guard connections.key(forID: id) == key else { return attempted }
        connectionProgress[id] = nil
        // every Blueprint failed: the connection itself couldn’t be read (sign-in, permission, network)
        if !attempted.isEmpty && failures.count == attempted.count && !Task.isCancelled { connectionErrors[id] = failures[0] }
        return attempted
    }

    /// Why a connection couldn’t be read, from any read: every Blueprint of
    /// its last run failed, else its last content cache sweep failed (a
    /// sign-in failure shows there too, also without tracked Blueprints).
    /// A stop isn’t a failure.
    func connectionFailure(_ id: UUID) -> String? {
        if let error = connectionErrors[id] { return error }
        guard let error = cachesModel(for: id).error, error != Self.stopped else { return nil }
        return error
    }

    /// The connection section’s line for it: what couldn’t be read, and why.
    func connectionFailureLine(_ id: UUID) -> String? {
        if let error = connectionErrors[id] { return "Couldn’t be read: \(error)" }
        return connectionFailure(id).map { "The content caches couldn’t be read: \($0)" }
    }

    /// Try Again in a connection’s section: its Blueprints, and its content
    /// caches when their last sweep failed.
    func retry(connection id: UUID) {
        startRefresh(connection: id)
        let caches = cachesModel(for: id)
        if caches.error != nil && caches.error != Self.stopped && !caches.isSweeping { Task { await caches.sweep() } }
    }

    /// Reads one connection’s Blueprints again (its section’s Refresh or Try Again).
    func startRefresh(connection id: UUID) {
        guard connectionRuns[id] == nil, connections.connectionHeld(id: id) != nil else { return }
        Task {
            _ = await readConnection(id, onlyUnread: false)
            let name = connectionName(id)
            if let failure = connectionErrors[id] {
                Self.announce(failure == Self.stopped ? "Refresh of \(name) stopped" : "\(name) couldn’t be read")
            } else {
                let failed = trackedBlueprints(of: id).filter { errors[$0.id] != nil && errors[$0.id] != Self.stopped }.count
                Self.announce(failed == 0 ? "\(name) refreshed" : "\(name) refreshed; \(Plural.count(failed, "Blueprint")) couldn’t be read")
            }
        }
    }

    /// Stops the reading of one connection; the others carry on, and what was read stays.
    func stopRefresh(connection id: UUID) {
        connectionRuns[id]?.cancel()
    }

    /// The connection’s Blueprints are being read.
    func isReading(connection id: UUID) -> Bool {
        connectionProgress[id] != nil
    }

    /// Another connection in view, earlier in the list, reads the same Jamf
    /// Pro (region and environment): its name, so the section can say so.
    func sameJamfPro(as id: UUID) -> String? {
        let inView = connections.connectionsInView
        guard let index = inView.firstIndex(where: { $0.id == id }) else { return nil }
        let tenant = ConnectionsModel.tenant(of: inView[index])
        return inView[..<index].first { ConnectionsModel.tenant(of: $0) == tenant }.map { ConnectionMenuText.name(of: $0) }
    }

    /// What a refresh or an Inspect that ended with Stop leaves in `errors`.
    nonisolated static let stopped = "Stopped."

    /// A refresh or an Inspect that is running, and the connection it reads.
    private struct Run {
        let task: Task<Void, Never>
        let key: String
    }

    /// The first look at a connection reads each of its tracked Blueprints
    /// that has no refresh yet, one after another (the Overview asks for it).
    /// Not tied to the view that asks: only Stop, or a switch of connection,
    /// ends it. A Blueprint whose last read was stopped isn’t read again.
    func readFirstTime() {
        firstReadsWanted = true
        // the connections changed and the switch hasn't been made yet: it starts the first reads itself
        // once the old results are gone; reads started now would be stopped by it, halfway through
        if let handled = followedKeyHandled, handled != followedKey { return }
        let key = connections.viewKey
        if let firstReads, firstReads.key == key { return }
        let ids = connectionIDsInView
        // the earlier first reads end only when a connection they read left the view;
        // otherwise they carry on, and these wait for their connections’ runs
        if let old = firstReads, !Set(old.ids).isSubset(of: ids) { old.task.cancel() }
        let token = UUID()
        let task = Task { [weak self] in
            if let self, self.connections.viewKey == key { await self.readConnections(self.connectionIDsInView, onlyUnread: true) }
            if self?.firstReads?.token == token {
                self?.firstReads = nil
                self?.updateReadingAll()
            }
        }
        firstReads = (key, token, ids, task)
        updateReadingAll()
    }

    /// Refresh All, run by the model so Stop (`stopReadingAll`) can end it.
    /// `everyHeld`: the menu bar item’s, which reads what it shows (every
    /// connection held), then the content caches.
    func startRefreshAll(everyHeld: Bool = false) {
        guard refreshAllRun == nil else { return }
        let token = UUID()
        let task = Task { [weak self] in
            if everyHeld, let self {
                await self.read(connections: self.connectionIDsHeld)
                if !Task.isCancelled { await self.sweepCaches(of: self.connectionIDsHeld) }
            } else {
                await self?.refreshAll()
            }
            if self?.refreshAllRun?.token == token {
                self?.refreshAllRun = nil
                self?.updateReadingAll()
                self?.announceRefreshAll(stopped: Task.isCancelled)
            }
        }
        refreshAllRun = (token, task)
        updateReadingAll()
    }

    /// Stop Refresh on the Overview: ends the first reads and Refresh All,
    /// with the read each of them is doing; what was read so far stays.
    func stopReadingAll() {
        firstReads?.task.cancel()
        refreshAllRun?.task.cancel()
        for run in connectionRuns.values { run.cancel() }
    }

    /// Tells VoiceOver how a read people started themselves ended (never
    /// for the automatic refresh, which runs unattended).
    nonisolated static func announce(_ text: String) {
        Task { @MainActor in AccessibilityNotification.Announcement(text).post() }
    }

    private func announceRefreshAll(stopped: Bool) {
        if stopped { return Self.announce("Refresh stopped") }
        let failed = connectionIDsInView.flatMap { trackedBlueprints(of: $0) }
            .filter { errors[$0.id] != nil && errors[$0.id] != Self.stopped }.count
        let unread = connectionIDsInView.filter { connectionErrors[$0] != nil }.count
        var parts = ["Refresh finished"]
        if unread > 0 { parts.append("\(Plural.count(unread, "connection")) couldn’t be read") }
        if failed > 0 { parts.append("\(Plural.count(failed, "Blueprint")) couldn’t be read") }
        Self.announce(parts.joined(separator: "; "))
    }

    /// Refresh or Try Again on a Blueprint: the read, then what came of it for VoiceOver.
    func refreshAnnouncing(_ id: UUID) async {
        await refresh(id)
        guard let name = tracked(id)?.blueprintName else { return }
        switch errors[id] {
        case nil: Self.announce("\(name) refreshed")
        case Self.stopped?: Self.announce("Refresh of \(name) stopped")
        default: Self.announce("\(name) couldn’t be refreshed")
        }
    }

    private func updateReadingAll() {
        isReadingAll = firstReads != nil || refreshAllRun != nil || !connectionRuns.isEmpty
    }

    /// A tracked Blueprint’s page opened: reads it when it has never been
    /// read and isn’t being read; not tied to the page, so leaving it never
    /// stops the read.
    func readIfNeverRead(_ id: UUID) {
        guard results[id] == nil, errors[id] == nil, !refreshing.contains(id) else { return }
        Task { await refresh(id) }
    }

    /// Refreshes a tracked Blueprint; `stopRefresh` can end it, and so does
    /// canceling the caller (Stop in the automatic refresh).
    func refresh(_ id: UUID) async {
        let key = runKey(id)
        // a read of what the connection pointed at before (its environment changed): let it end first
        if let old = running[id], old.key != key {
            old.task.cancel()
            await old.task.value
            if running[id]?.task == old.task { endRun(id) }
        }
        guard tracked(id) != nil, !refreshing.contains(id) else { return }
        // busy from here, before the read starts: a second call in the same turn does nothing
        refreshing.insert(id)
        errors[id] = nil
        let task = Task { await read(id, key: key) }
        running[id] = Run(task: task, key: key)
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        // only this call’s own read: a later one may have taken its place
        guard running[id]?.task == task else { return }
        endRun(id)
        // changed while it read: once more, so the change shows (not after a Stop)
        if readAgain.remove(id) != nil, !task.isCancelled { await refresh(id) }
    }

    private func endRun(_ id: UUID) {
        running[id] = nil
        refreshing.remove(id)
        progress[id] = nil
    }

    /// Stops the refresh of a tracked Blueprint; the previous one stays.
    func stopRefresh(_ id: UUID) {
        readAgain.remove(id)
        running[id]?.task.cancel()
    }

    /// The Blueprint is still tracked and in view, and its connection is
    /// still the one the read started with (`key`): only then does its result count.
    private func isCurrent(_ id: UUID, key: String) -> Bool {
        tracked(id) != nil && runKey(id) == key
    }

    /// Reads a tracked Blueprint (`key`: its connection’s, taken before
    /// the first wait). A switch of Demo Mode or the connection meanwhile
    /// drops its result, so nothing lands in the other side’s history, and
    /// so does Stop Tracking, so nothing is saved after its history is deleted.
    private func read(_ id: UUID, key: String) async {
        guard let tracked = tracked(id) else { return }
        let history = history
        let isDemo = isDemo
        do {
            let client = try connections.client(for: tracked.connectionID, missing: "this Blueprint")
            let catalog = await appleReleases()
            // stopped while Apple’s data was read: a stop, not unreachable data
            try Task.checkCancellation()
            // the refresh before, off the main thread (one file, by its name), unless it is in memory
            let previous: HistorySnapshot?
            if let newest = newestSnapshots[id] { previous = newest }
            else if let history { previous = await Task.detached(priority: .utility) { history.latest(for: id) }.value }
            else { previous = nil }
            var workflow = RefreshWorkflow(client: client, catalog: catalog, serverTimeZone: connections.serverTimeZone(for: tracked.connectionID))
            if let catalog { workflow.firstPosted = firstPostings(catalog, demo: isDemo) }
            // what earlier refreshes remembered of the devices' reported deadlines, off the main thread
            if isDemo {
                workflow.reportedDeadlines = demoReportedDeadlines[id] ?? ReportedDeadlines()
                workflow.seedsDemoDeadlines = true
            }
            else if let history { workflow.reportedDeadlines = await Task.detached(priority: .utility) { history.reportedDeadlines(for: id) }.value }
            var result = try await workflow.run(tracked, previousScope: previous?.scope) { step in
                Task { @MainActor in if self.refreshing.contains(id) { self.progress[id] = step } }
            }
            guard isCurrent(id, key: key) else { return }
            connections.noteServerTimeZone(looksWrong: result.serverTimeZoneLooksWrong, for: tracked.connectionID)
            // what this refresh is compared with: this session’s last complete refresh, else the history’s newest
            let before = baselines[id] ?? previous?.devices
            let standing = RefreshStanding(devices: result.devices, before: before)
            // only after a complete refresh worth saving, as the history: one that measured nothing would forget them
            let remember = standing == .complete
                ? Self.reportedDeadlinesToKeep(updated: result.reportedDeadlines, previous: workflow.reportedDeadlines, counts: result.counts)
                : workflow.reportedDeadlines
            var saveProblem: String?
            if isDemo {
                demoReportedDeadlines[id] = remember
            } else if let history, remember != workflow.reportedDeadlines {
                saveProblem = await Task.detached(priority: .utility) { () -> String? in
                    do { try history.saveReportedDeadlines(remember, for: id) } catch { return error.localizedDescription }
                    return nil
                }.value
                guard isCurrent(id, key: key) else { return }
            }
            // nothing measured (the banner says so): a snapshot of zero devices would only drop the chart;
            // an incomplete refresh is shown with its warning, never saved (it would bend the chart)
            if let note = standing.note { result.problems.append(note) }
            if standing == .complete, result.counts.isWorthSaving, let history {
                let seeds = isDemo && previous == nil ? demoHistory(result) : []
                let snapshot = HistorySnapshot(date: result.date, target: result.rule, ruleKey: result.ruleKey, devices: result.devices,
                                               scope: result.scope)
                // saved and read back off the main thread
                let (entries, problem) = await Task.detached(priority: .utility) { () -> ([HistoryEntry], String?) in
                    do {
                        for seed in seeds { try history.save(seed, for: id) }
                        try history.save(snapshot, for: id)
                    } catch {
                        return (history.entries(for: id), error.localizedDescription)
                    }
                    return (history.entries(for: id), nil)
                }.value
                guard isCurrent(id, key: key) else { return }
                historyEntries[id] = entries
                newestSnapshots[id] = snapshot
                if let problem { saveProblem = saveProblem ?? problem }
            }
            // a history that can’t be written: said on the dashboard and in the activity log, never silent
            if let saveProblem {
                result.problems.append("This refresh couldn’t be saved in the history on this Mac: \(saveProblem)")
                connections.activityLog.recordAction("The history of “\(tracked.blueprintName)” couldn’t be saved",
                                                     note: saveProblem, isWarning: true)
            }
            previousSnapshots[id] = previous
            // what changed since the refresh before (this session’s last complete one, else the history’s):
            // never on the first, never from an incomplete refresh
            if standing == .complete {
                var notices = RefreshNotices.between(previous: before, current: result.devices, rule: notifier.rule(for: id, demo: isDemo),
                                                     name: result.blueprintName)
                // with two or more connections, which organization’s Blueprint it is
                if savedConnectionCount >= 2 {
                    for index in notices.indices { notices[index].subtitle = connectionName(tracked.connectionID) }
                }
                notifier.post(notices, demo: isDemo)
                // the next refresh is compared with this one; not with one that measured nothing
                if result.counts.isWorthSaving { baselines[id] = result.devices }
            }
            standings[id] = standing
            // renamed in Jamf Pro: the sidebar, the window, notifications and reports follow
            if !isDemo, !result.blueprintName.isEmpty, result.blueprintName != tracked.blueprintName {
                rename(id, to: result.blueprintName)
                result.tracked.blueprintName = result.blueprintName
            }
            results[id] = result
            // one Blueprint read: its connection can be read again
            connectionErrors[tracked.connectionID] = nil
        } catch is CancellationError {
            if isCurrent(id, key: key) { errors[id] = Self.stopped }
        } catch {
            if isCurrent(id, key: key) { errors[id] = ConnectionsModel.failureText(error) }
        }
    }

    /// What to remember of the devices’ reported deadlines after a refresh:
    /// what it found, only when it is worth saving (`isWorthSaving`, the
    /// history’s rule) and measured at least one device; otherwise what was
    /// remembered before. A refresh of no devices at all (a scope group that
    /// answers empty for a moment) would forget every remembered posting.
    nonisolated static func reportedDeadlinesToKeep(updated: ReportedDeadlines, previous: ReportedDeadlines,
                                                    counts: CategoryCounts) -> ReportedDeadlines {
        counts.isWorthSaving && counts.total > 0 ? updated : previous
    }

    /// Apple’s release data, read at most once an hour and shared by every
    /// connection in view (Demo Mode’s apart); nil when it can’t be read (a
    /// refresh then stops and keeps the previous one). Read again after a
    /// change of the connections in view.
    private func appleReleases() async -> AppleReleases.Catalog? {
        let key = isDemo ? "demo" : "live"
        if let catalog, catalog.key == key, Date().timeIntervalSince(catalog.date) < 3_600 { return catalog.value }
        let read: AppleReleases.Catalog?
        if let releasesOverride { read = try? await releasesOverride() } else { read = try? await connections.appleReleases().catalog() }
        guard let fetched = read else { return nil }
        catalog = (key, fetched, Date())
        return fetched
    }

    /// The first public posting date seen of each build, with the catalog’s
    /// new ones added: saved, or in memory only in Demo Mode.
    private func firstPostings(_ catalog: AppleReleases.Catalog, demo: Bool) -> [String: Date] {
        guard demo else { return FirstPostings.remember(catalog, in: connections.defaults) }
        demoFirstPostings = FirstPostings.merged(demoFirstPostings, with: catalog)
        return demoFirstPostings
    }

    /// The zone the “Server Time Zone Set Wrong” Demo Situation reads status times in.
    static let demoWrongServerTimeZone = "Europe/Amsterdam"

    /// Five earlier days for demo mode, from JTKit’s samples
    /// (`DemoSoftwareUpdate.pastRefreshes`), so its chart has a history:
    /// each day back, fewer devices on target; four and five days back the
    /// software update was another one, and two and three days back a pilot
    /// group was in the scope too. The chart marks those refreshes.

    private func demoHistory(_ result: RefreshResult) -> [HistorySnapshot] {
        var seeds: [HistorySnapshot] = []
        // the organization whose Blueprint this is (Contoso Europe has its own history)
        let organizations: [DemoSoftwareUpdate.Organization] = [.contoso, .contosoEurope]
        let pasts = organizations.flatMap { $0.pastRefreshes(now: result.date) }
        for past in pasts
        where past.blueprintID.lowercased() == result.tracked.blueprintID.lowercased() {
            let block = JamfPlatform.SoftwareUpdateBlock(stepIndex: 0, componentIndex: 0, enforcement: past.enforcement)
            var devices = result.devices
            for index in devices.indices where devices[index].category == .onTarget && !past.onTarget.contains(Int(devices[index].jamfID) ?? -1) {
                devices[index].category = .inProgress
            }
            // the pilot group’s own devices, in the scope then only
            devices += past.formerMembers.map { Self.demoRow($0, at: result.date.addingTimeInterval(-Double(past.daysAgo) * 86_400)) }
            let date = result.date.addingTimeInterval(-Double(past.daysAgo) * 86_400)
            seeds.append(HistorySnapshot(date: date, target: RefreshWorkflow.rule([block]), ruleKey: RefreshWorkflow.ruleKey([block]),
                                         devices: devices, scope: result.scope + (past.extraScopeGroup.map { [GroupReference($0)] } ?? [])))
        }
        return seeds
    }

    /// A device of the demo’s pilot group as an earlier refresh measured it:
    /// its inventory only (Jamf answers nothing for it today).
    private static func demoRow(_ device: DemoSoftwareUpdate.Device, at date: Date) -> DeviceStatus {
        let member = JamfPro.GroupMember(id: String(device.number), kind: device.family == .mac ? .computer : .mobileDevice,
                                         name: device.name, serialNumber: device.serial, managementID: device.managementID,
                                         osVersion: device.osVersion, model: device.model, modelIdentifier: device.modelIdentifier,
                                         timeZone: device.timeZone, lastContact: date, managed: true, supervised: device.supervised,
                                         ddmEnabled: true)
        return Classifier.classify(DeviceInput(member: member),
                                   context: ClassificationContext(target: OSVersion(DemoSoftwareUpdate.targetVersion), now: date))
    }

    // MARK: Status items

    /// Every status item of a device by its management ID, read now (not
    /// kept: neither here nor in the history). Empty when Jamf Pro has no
    /// report for it.
    func statusItems(managementID: String?, isComputer: Bool) async throws -> [JamfPro.StatusItem] {
        try await statusItems(managementID: managementID, isComputer: isComputer, connectionID: connectionID)
    }

    /// The same, read from that connection.
    func statusItems(managementID: String?, isComputer: Bool, connectionID: UUID?) async throws -> [JamfPro.StatusItem] {
        guard let managementID, !managementID.isEmpty else {
            throw RefreshError("The device has no management ID in Jamf Pro, so its status report can’t be read.")
        }
        // none given: the connection in use was meant, and there is none
        guard let connectionID else { throw RefreshError(ConnectionsModel.noConnectionInUse) }
        let client = try connections.client(for: connectionID, missing: "this device")
        let items = try await client.statusItems(managementID: managementID, kind: isComputer ? .computer : .mobileDevice) ?? []
        return items.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
    }

    // MARK: Report as PDF

    /// The PDF report of these tracked Blueprints (all when nil), from their
    /// last refresh in this session and their history; nothing is read from Jamf.
    func reportPDF(_ ids: [UUID]? = nil, created: Date = Date()) async -> Data {
        let chosen = ids.map { wanted in trackedBlueprints.filter { wanted.contains($0.id) } } ?? trackedBlueprints
        var parts = reportParts(chosen)
        // with All Connections, the Blueprint names its connection
        if showsSeveralConnections {
            for index in parts.indices { parts[index].connectionName = connectionName(parts[index].tracked.connectionID) }
        }
        // the Blueprint on screen, with All Connections: its connection in the title too
        let connection = ids != nil && showsSeveralConnections ? chosen.first.map { connectionName($0.connectionID) } : nil
        return await ReportPDF.make(parts, demo: isDemo, created: created, connection: connection)
    }

    private func reportParts(_ list: [TrackedBlueprint]) -> [ReportPDF.Part] {
        list.map { tracked in
            var part = ReportPDF.Part(tracked: tracked, result: results[tracked.id], saved: newestSaved(tracked.id), snapshots: snapshots(tracked.id))
            part.sites = cachesModel(for: tracked.connectionID).sites(of: part.result?.devices ?? [])
            return part
        }
    }

    /// One connection’s report, to send to that organization: its tracked
    /// Blueprints only, its name in the title.
    func reportPDF(connection id: UUID, created: Date = Date()) async -> Data {
        await ReportPDF.make(reportParts(trackedBlueprints(of: id)), demo: isDemo, created: created, connection: reportConnectionName(id))
    }

    /// A connection’s name in its own report: “Name (2)” for the second of
    /// the connections in view with the same name, so their reports differ.
    func reportConnectionName(_ id: UUID) -> String {
        let name = connectionName(id)
        let same = connectionIDsInView.filter { connectionName($0) == name }
        guard same.count > 1, let index = same.firstIndex(of: id), index > 0 else { return name }
        return "\(name) (\(index + 1))"
    }

    /// The names that two or more connections in view share.
    var repeatedConnectionNames: [String] {
        let names = connectionIDsInView.map(connectionName)
        return Array(NSOrderedSet(array: names.filter { name in names.count { $0 == name } > 1 })).compactMap { $0 as? String }
    }

    /// The combined report of every connection in view: its first page says
    /// it covers several organizations and lists them.
    func combinedReportPDF(created: Date = Date()) async -> Data {
        let organizations = connectionIDsInView.map { id in
            ReportPDF.Organization(name: connectionName(id), line: summary(of: id).line, parts: reportParts(trackedBlueprints(of: id)))
        }
        return await ReportPDF.makeCombined(organizations, demo: isDemo, created: created)
    }

    /// The report’s file name: the Blueprint’s or “All Blueprints”, the day, and Demo in Demo Mode.
    func reportName(_ id: UUID?, day: Date = Date()) -> String {
        let tracked = id.flatMap { tracked($0) }
        var name = tracked?.blueprintName ?? "All Blueprints"
        // with All Connections, Blueprints of the same name in two organizations get apart
        if let tracked, showsSeveralConnections { name = "\(connectionName(tracked.connectionID)) – \(name)" }
        return Self.fileName("\(name) Report", day: day, demo: isDemo)
    }

    /// A connection’s report’s file name: its name, the day, and Demo in Demo Mode.
    func reportName(connection id: UUID, day: Date = Date()) -> String {
        Self.fileName("\(reportConnectionName(id)) Report", day: day, demo: isDemo)
    }

    /// Writes each connection in view’s own report into a folder, as
    /// “<connection> Report <day>.pdf” (“… 2.pdf” next to a file of that
    /// name: nothing is overwritten); the files written.
    /// A connection whose report couldn’t be written fails on its own: the
    /// others are still written, and both are told.
    func writeConnectionReports(to folder: URL, created: Date = Date()) async -> ConnectionReports {
        var reports = ConnectionReports()
        for id in connectionIDsInView where !trackedBlueprints(of: id).isEmpty {
            let data = await reportPDF(connection: id, created: created)
            let name = reportName(connection: id, day: created)
            var file = folder.appending(path: name)
            var number = 2
            while FileManager.default.fileExists(atPath: file.path) {
                file = folder.appending(path: name.replacingOccurrences(of: ".pdf", with: " \(number).pdf"))
                number += 1
            }
            do {
                try data.write(to: file, options: .withoutOverwriting)
                reports.written.append(file)
            } catch {
                reports.failed.append((connectionName(id), error.localizedDescription))
            }
        }
        reports.repeatedNames = repeatedConnectionNames
        return reports
    }

    /// What One PDF per Connection wrote, and which connections’ reports it couldn’t.
    struct ConnectionReports {
        var written: [URL] = []
        var failed: [(connection: String, reason: String)] = []
        /// Names two or more connections share: their reports are numbered “(2)”.
        var repeatedNames: [String] = []

        /// “2 of 3 Reports Saved”, or nil when every one was and no names repeat.
        var problemTitle: String? {
            if failed.isEmpty { return repeatedNames.isEmpty ? nil : "Reports Saved" }
            return written.isEmpty ? "The Reports Couldn’t Be Saved" : "\(written.count) of \(written.count + failed.count) Reports Saved"
        }

        var problemText: String {
            (failed.map { "The report of \($0.connection) couldn’t be saved: \($0.reason)" }
             + repeatedNames.map { "Several connections are named “\($0)”: their reports are numbered, as “\($0) (2)”. "
                 + "Check which organization each one is for before sending it." })
                .joined(separator: "\n")
        }
    }

    /// The combined report’s file name.
    func combinedReportName(day: Date = Date()) -> String {
        Self.fileName("All Connections Report", day: day, demo: isDemo)
    }

    /// “<name> <day>.pdf”, without the characters a file name can’t hold.
    nonisolated static func fileName(_ name: String, day: Date, demo: Bool) -> String {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        // a demo connection’s name already says Demo
        let marked = demo && !name.contains("(Demo)")
        return "\(safe) \(day.formatted(.iso8601.year().month().day()))\(marked ? " (Demo)" : "").pdf"
    }

    // MARK: Find a device

    /// What Find a Device searches: each tracked Blueprint’s refresh of this
    /// session, else the newest in its history. Nothing is read from Jamf.
    func searchSources() -> [DeviceSearch.Source] {
        // named with two or more connections, so a match in view reads like those Search All Connections adds
        let several = showsSeveralConnections || savedConnectionCount >= 2
        return trackedBlueprints.map { tracked in
            let name = several ? connectionName(tracked.connectionID) : nil
            let session = results[tracked.id].map { (devices: $0.devices, date: $0.date) }
            let found = Self.searched(session: session, standing: standings[tracked.id], saved: newestSaved(tracked.id))
            return DeviceSearch.Source(tracked: tracked, devices: found.devices, date: found.date, connectionName: name)
        }
    }

    /// The devices Find a Device searches for one tracked Blueprint: this
    /// session’s refresh, else the newest saved one with its unmeasured
    /// devices. A refresh that found no devices where the one before had some
    /// gives way to the saved one, as on the Overview (`latestCounts`); one
    /// with unread status reports doesn’t: it holds every device.
    nonisolated static func searched(session: (devices: [DeviceStatus], date: Date)?, standing: RefreshStanding?,
                                     saved: HistorySnapshot?) -> (devices: [DeviceStatus], date: Date?) {
        if let session, standing != .empty || saved == nil { return (session.devices, session.date) }
        return (saved?.searchableDevices ?? [], saved?.date)
    }

    /// The tracked Blueprints of the saved connections the window doesn’t
    /// show. In Demo Mode the other organization’s demo Blueprints: they
    /// have a saved refresh once they were read in this session.
    private var trackedElsewhere: [TrackedBlueprint] {
        let inView = Set(connectionIDsInView)
        if isDemo {
            let held = heldBlueprints.filter { !inView.contains($0.connectionID) }
            let heldIDs = Set(connectionIDsHeld)
            let rest = connections.demoChoice.connections
                .filter { !inView.contains($0.id) && !heldIDs.contains($0.id) }
                .flatMap { TrackedBlueprintList.demo(connectionID: $0.id) }
            return held + rest
        }
        let savedIDs = Set(connections.saved.records.map(\.id))
        return saved.filter { !inView.contains($0.connectionID) && savedIDs.contains($0.connectionID) }
    }

    /// Find a Device can also search the other connections’ Blueprints.
    var canSearchOtherConnections: Bool { !trackedElsewhere.isEmpty }

    /// Find a Device offers its scope (This Connection, All Connections)
    /// when there is more than one connection.
    var offersFindScope: Bool { savedConnectionCount >= 2 }

    /// The scope Find a Device starts with: what the window shows.
    var findScopeStart: DeviceSearch.Scope { showsSeveralConnections ? .allConnections : .thisConnection }

    /// Find a Device’s “This Connection”: the connection in use, else the
    /// first in view.
    var findConnectionID: UUID? {
        let inView = connectionIDsInView
        return connectionID.flatMap { inView.contains($0) ? $0 : nil } ?? inView.first
    }

    /// What Find a Device searches without reading anything: This
    /// Connection’s tracked Blueprints, or every one in view (All
    /// Connections adds `otherConnectionsSources`).
    func searchSources(_ scope: DeviceSearch.Scope) -> [DeviceSearch.Source] {
        let all = searchSources()
        guard scope == .thisConnection, let id = findConnectionID else { return all }
        return all.filter { $0.tracked.connectionID == id }
    }

    /// The line under Find a Device’s field: what it searches.
    func findHint(_ scope: DeviceSearch.Scope) -> String {
        DeviceSearch.hint(connection: scope == .allConnections && offersFindScope ? nil : findConnectionID.map(connectionName))
    }

    /// Find a Device’s “All Connections”: the other connections’
    /// Blueprints, from their newest saved refresh (read off the main
    /// thread); nothing is read from Jamf.
    func otherConnectionsSources() async -> [DeviceSearch.Source] {
        guard let history else { return [] }
        let list = trackedElsewhere
        let every = isDemo ? connections.demoChoice.connections : connections.saved.records.map(\.connection)
        let names = Dictionary(list.map { tracked in
            (tracked.connectionID, every.first { $0.id == tracked.connectionID }.map { ConnectionMenuText.name(of: $0) } ?? "")
        }) { first, _ in first }
        let latest = await Task.detached(priority: .utility) { list.map { history.latest(for: $0.id) } }.value
        return zip(list, latest).map { tracked, last in
            DeviceSearch.Source(tracked: tracked, devices: last?.searchableDevices ?? [], date: last?.date,
                                connectionName: names[tracked.connectionID])
        }
    }

    /// A device the device list is asked to show and select (Find a Device).
    var deviceToShow: DeviceKey?

    /// Opens a device in its Blueprint’s device list.
    func show(_ match: DeviceSearch.Match) {
        let key = DeviceKey(tracked: match.trackedID, device: match.device.id,
                            name: match.device.name.isEmpty ? match.device.serial : match.device.name, foundIn: match.date)
        // another connection’s: the window switches to it first
        if !trackedBlueprints.contains(where: { $0.id == match.trackedID }) {
            // never left waiting when its Blueprint can’t be shown: the next page opened would flip to Devices
            deviceToShow = show(trackedID: match.trackedID) ? key : nil
            return
        }
        selection = .blueprint(match.trackedID)
        deviceToShow = key
    }

    // MARK: Open in Jamf Pro

    /// The devices’ pages in the connection in use’s Jamf Pro; empty without a web address.
    func pages(of devices: [DeviceStatus]) -> [URL] {
        devices.compactMap { JamfProPages.device($0, base: connections.jamfProWebAddress) }
    }

    /// The devices’ pages in Jamf Pro (of the tracked Blueprint’s connection);
    /// empty without a web address.
    func pages(of devices: [DeviceStatus], in id: UUID) -> [URL] {
        let base = tracked(id).flatMap { connections.jamfProWebAddress(for: $0.connectionID) }
        return devices.compactMap { JamfProPages.device($0, base: base) }
    }

    /// The tracked Blueprint’s page in Jamf Pro; nil without a web address.
    func page(of id: UUID) -> URL? {
        tracked(id).flatMap { JamfProPages.blueprint(id: $0.blueprintID, base: connections.jamfProWebAddress(for: $0.connectionID)) }
    }

    /// Opens the pages in the browser: asks first above `JamfProPages.askAbove`
    /// unless `confirmed`; in Demo Mode shows them instead. Nothing is sent to Jamf.
    func open(_ urls: [URL], confirmed: Bool = false) {
        guard !urls.isEmpty else { return }
        if !confirmed && urls.count > JamfProPages.askAbove {
            pagesToConfirm = urls
            return
        }
        pagesToConfirm = nil
        if isDemo {
            demoPages = urls
            return
        }
        urls.forEach(openPage)
    }

    // MARK: Inspect

    /// Devices inspected at a time between two counts of “8 of 120”.
    static let inspectBatch = 8

    /// Inspects devices of a tracked Blueprint, a few at a time so the count
    /// moves; one Inspect per tracked Blueprint at a time. `stopInspect` ends
    /// it, and so does canceling the caller; what it found so far stays.
    func inspect(_ devices: [DeviceStatus], in id: UUID) async {
        guard results[id] != nil, inspectRuns[id] == nil, !devices.isEmpty else { return }
        let key = runKey(id)
        let keys = Set(devices.map { DeviceKey(tracked: id, device: $0.id) })
        inspecting.formUnion(keys)
        inspectErrors[id] = nil
        inspectProgress[id] = (0, devices.count)
        let task = Task { await runInspect(devices, in: id, key: key) }
        inspectRuns[id] = Run(task: task, key: key)
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        guard inspectRuns[id]?.task == task else { return }
        inspectRuns[id] = nil
        inspecting.subtract(keys)
        inspectProgress[id] = nil
    }

    /// Stops the Inspect of a tracked Blueprint; what it found so far stays.
    func stopInspect(_ id: UUID) {
        inspectRuns[id]?.task.cancel()
    }

    private func runInspect(_ devices: [DeviceStatus], in id: UUID, key: String) async {
        guard let result = results[id] else { return }
        do {
            let connectionID = result.tracked.connectionID
            let client = try connections.client(for: connectionID, missing: "this Blueprint")
            let catalog = await appleReleases()
            let context = InspectContext(blueprintID: result.tracked.blueprintID, blueprintName: result.blueprintName,
                                         target: nil, since: result.blueprintChanged, blueprintChanged: result.blueprintChanged,
                                         now: Date(), serverTimeZone: connections.serverTimeZone(for: connectionID), catalog: catalog,
                                         current: result.health?.current)
            let workflow = InspectWorkflow(client: client)
            var done = 0
            for start in stride(from: 0, to: devices.count, by: Self.inspectBatch) {
                try Task.checkCancellation()
                let batch = devices[start..<min(start + Self.inspectBatch, devices.count)]
                let ids = Set(batch.map(\.id))
                let members = result.members.filter { ids.contains(RefreshWorkflow.key($0)) }
                let found = try await workflow.run(members, rows: result.devices, context: context)
                // a switch of connection or Stop Tracking meanwhile: nothing of it is kept
                guard isCurrent(id, key: key) else { return }
                let now = Date()
                for inspection in found {
                    inspections[DeviceKey(tracked: id, device: inspection.id)] = inspection
                    inspectedAt[DeviceKey(tracked: id, device: inspection.id)] = now
                }
                done += batch.count
                inspecting.subtract(ids.map { DeviceKey(tracked: id, device: $0) })
                inspectProgress[id] = (done, devices.count)
            }
        } catch {
            guard isCurrent(id, key: key) else { return }
            inspectErrors[id] = Task.isCancelled || error is CancellationError ? Self.stopped : ConnectionsModel.failureText(error)
        }
    }

    /// Why the last Inspect of a tracked Blueprint stopped; nil when it didn’t.
    func inspectError(in id: UUID) -> String? {
        inspectErrors[id]
    }

    /// The Inspect of a tracked Blueprint is running.
    func isInspectRunning(in id: UUID) -> Bool {
        inspectProgress[id] != nil
    }

    func inspection(of device: DeviceStatus, in id: UUID) -> InspectResult? {
        inspections[DeviceKey(tracked: id, device: device.id)]
    }

    /// When the device was inspected; nil when it wasn’t.
    func inspectionDate(of device: DeviceStatus, in id: UUID) -> Date? {
        inspectedAt[DeviceKey(tracked: id, device: device.id)]
    }

    /// “Inspected 3 hours ago, before the last refresh”: when the Inspect
    /// shown in a device’s detail was done, and whether a refresh came after it.
    func inspectionLine(of device: DeviceStatus, in id: UUID, now: Date = Date()) -> String? {
        guard let date = inspectionDate(of: device, in: id) else { return nil }
        return Self.inspectionLine(date, refreshed: results[id]?.date, now: now)
    }

    nonisolated static func inspectionLine(_ date: Date, refreshed: Date?, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .full
        let before = refreshed.map { $0 > date } ?? false
        return "Inspected \(formatter.localizedString(for: date, relativeTo: now))" + (before ? ", before the last refresh" : "")
    }

    func isInspecting(_ device: DeviceStatus, in id: UUID) -> Bool {
        inspecting.contains(DeviceKey(tracked: id, device: device.id))
    }

    // MARK: Exports

    func csv(_ id: UUID) -> String? {
        guard let result = results[id] else { return nil }
        return CSV.document(header: DeviceStatus.csvColumns, lines: result.devices.map(\.csvLine))
    }

    func summary(_ id: UUID) -> String? {
        guard let result = results[id] else { return nil }
        // the refresh saved before this one, kept in memory by the refresh (no reading here)
        let previous = StatusSummary.previous(previousSnapshots[id], target: result.rule, ruleKey: result.ruleKey)
        var notes: [String] = []
        if let change = result.scopeChange { notes.append(change.text) }
        if let line = BlueprintHealth.dashboardLine(result.notCoveredCount) { notes.append(line) }
        if let coverage = result.coverage {
            notes.append("Compared with \(coverage.group.name): \(coverage.notReached.count) of \(Plural.count(coverage.members, "device")) not reached by the Blueprint")
        }
        if let started = result.tracked.updateStarted {
            notes.append("Update started set by hand: \(started.formatted(date: .abbreviated, time: .shortened))")
        }
        return StatusSummary.text(group: result.blueprintName, devices: result.devices, measuredAgainst: result.rule,
                                  previous: previous, staleDays: 30, date: result.date, notes: notes)
    }

    /// Reads Apple’s release data again at the next refresh.
    func forgetReleaseData() {
        catalog = nil
    }

    /// When the connections in view change, nothing stays of a connection
    /// that left the view or now reads another tenant; what was read for
    /// those still in view as they were (`kept`, by connection ID) stays.
    func connectionChanged(keeping kept: Set<UUID> = []) {
        // the connection in use’s caches start over only when it changed
        if kept.isEmpty || connections.inUseKey != cachesKey {
            caches.connectionChanged()
            cachesKey = connections.inUseKey
        }
        for (id, model) in connectionCaches where !kept.contains(id) {
            model.connectionChanged()
            connectionCaches[id] = nil
        }
        for (id, model) in waitingCaches where !kept.contains(id) {
            model.connectionChanged()
            waitingCaches[id] = nil
        }
        // the Blueprints whose results stay: still in view, on a connection that didn’t change
        let staying = Set(heldBlueprints.filter { kept.contains($0.connectionID) }.map(\.id))
        let keys = Set(keysHeld().values)
        // the reads and Inspects of the connections that left end now; their results would be dropped anyway
        for run in running.values where !keys.contains(run.key) { run.task.cancel() }
        for run in inspectRuns.values where !keys.contains(run.key) { run.task.cancel() }
        // the connections that left stop being read; the others carry on
        for (id, run) in connectionRuns where !kept.contains(id) {
            run.cancel()
            connectionRuns[id] = nil
        }
        connectionProgress = connectionProgress.filter { kept.contains($0.key) }
        connectionErrors = connectionErrors.filter { kept.contains($0.key) }
        // the first reads end when a connection they read left or changed, also a run started for
        // the new key before the old results were gone (the switch starts its own); when every one
        // of their connections stays, they carry on, so a connection that stays isn’t stopped
        if let first = firstReads, !Set(first.ids).isSubset(of: kept) { first.task.cancel() }
        firstReads = nil
        unreadOnlyRuns = unreadOnlyRuns.filter { kept.contains($0) }
        updateReadingAll()
        readAgain = readAgain.filter(staying.contains)
        inspectErrors = inspectErrors.filter { staying.contains($0.key) }
        results = results.filter { staying.contains($0.key) }
        historyEntries = historyEntries.filter { staying.contains($0.key) }
        newestSnapshots = newestSnapshots.filter { staying.contains($0.key) }
        previousSnapshots = previousSnapshots.filter { staying.contains($0.key) }
        standings = standings.filter { staying.contains($0.key) }
        baselines = baselines.filter { staying.contains($0.key) }
        errors = errors.filter { staying.contains($0.key) }
        inspections = inspections.filter { staying.contains($0.key.tracked) }
        inspectedAt = inspectedAt.filter { staying.contains($0.key.tracked) }
        forgetReleaseData()
        // Demo Mode’s situation and Stop Tracking start over only when Demo Mode or the demo
        // connections in view change; not when only the connections held do (Settings › Automation)
        let viewKey = Self.demoViewKey(connections)
        if viewKey != demoViewKey || !isDemo {
            demoViewKey = viewKey
            demoTracked = nil
            demoStopped = []
            demoSituation = .sampleData
            connections.demo.appleReleaseServer.isUnreachable = false
            connections.demo.jamfPlatformEuropeServer.isUnreachable = false
            connections.demoServerTimeZone = nil
            notifier.demoNotificationsOff = false
        } else if let list = demoTracked {
            // the demo Blueprints of the connections now held, as changed in this session
            let edited = Dictionary(list.map { ($0.id, $0) }) { first, _ in first }
            demoTracked = connectionIDsHeld.flatMap { TrackedBlueprintList.demo(connectionID: $0) }
                .filter { !demoStopped.contains($0.id) }
                .map { edited[$0.id] ?? $0 }
            generation += 1
        }
        // a Blueprint that stays in view stays open (or one the menu bar asked
        // for, now in view); anything else goes back to the Overview
        let inView = Set(trackedBlueprints.map(\.id))
        if let wanted = selectAfterChange, inView.contains(wanted) {
            selectAfterChange = nil
            selection = .blueprint(wanted)
            return
        }
        if case .blueprint(let id) = selection, staying.contains(id), inView.contains(id) { return }
        selection = .overview
    }

    /// Demo Mode and its connections in view, for `connectionChanged`.
    private static func demoViewKey(_ connections: ConnectionsModel) -> String {
        connections.demoChoice.isActive ? "demo#" + connections.viewKey : "live"
    }

    /// A Blueprint the menu bar item opened on a connection the window
    /// didn’t show: selected once the window shows that connection.
    @ObservationIgnored private var selectAfterChange: UUID?

    /// Opens a tracked Blueprint in the window (the menu bar item): when
    /// the window doesn’t show its connection, the window switches to it.
    @discardableResult
    func show(trackedID id: UUID) -> Bool {
        if trackedBlueprints.contains(where: { $0.id == id }) {
            selection = .blueprint(id)
            return true
        }
        if isDemo {
            // the other demo organization’s Blueprint (Find a Device): the window switches to that organization
            let demo = connections.demoChoice.connections.flatMap { TrackedBlueprintList.demo(connectionID: $0.id) }
            guard let tracked = tracked(id) ?? demo.first(where: { $0.id == id }), !demoStopped.contains(id) else { return false }
            selectAfterChange = id
            connections.demoChoice.isAllChosen = false
            connections.demoChoice.selectedID = tracked.connectionID
            return true
        }
        guard let tracked = tracked(id) ?? saved.first(where: { $0.id == id }) else { return false }
        selectAfterChange = id
        connections.allChoice.isChosen = false
        connections.activeID = tracked.connectionID
        return true
    }
}

struct RefreshError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
