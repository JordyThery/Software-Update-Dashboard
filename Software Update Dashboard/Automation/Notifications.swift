import Foundation
import JTKit
import Observation
import UserNotifications

/// What one tracked Blueprint notifies about.
nonisolated struct NotificationRule: Codable, Hashable, Sendable {
    /// Notify when the share on target reaches this level or drops below it; nil: off.
    var shareLevel: Int?
    /// Notify when devices are newly failed or stuck.
    var failedOrStuck = false

    var isOn: Bool { shareLevel != nil || failedOrStuck }
    static let defaultLevel = 90
}

/// One notification, in plain words.
nonisolated struct RefreshNotice: Hashable, Sendable {
    var title: String
    var body: String
    /// The connection’s name, when two or more connections are saved.
    var subtitle: String? = nil
}

/// What changed between two refreshes of a tracked Blueprint. Only a change
/// notifies: never the first refresh, never the same state again.
nonisolated enum RefreshNotices {
    /// A downloaded update that didn’t install after the deadline that
    /// counts: the Blueprint’s current one. An earlier step left past its
    /// own deadline reads “not installed after its deadline” too, but the
    /// device isn’t past the deadline until the current one has passed.
    static func isStuck(_ device: DeviceStatus) -> Bool {
        device.pastDeadline == true
            && device.diagnosis.range(of: "not installed after", options: .caseInsensitive) != nil
    }

    static func between(previous: [DeviceStatus]?, current: [DeviceStatus], rule: NotificationRule,
                        name: String) -> [RefreshNotice] {
        // never the first refresh, nor the first with devices: every failed device would be “new”
        guard let previous, !previous.isEmpty, rule.isOn else { return [] }
        var notices: [RefreshNotice] = []
        if let level = rule.shareLevel, let before = CategoryCounts(previous).percentOnTarget,
           let now = CategoryCounts(current).percentOnTarget {
            let shown = CategoryCounts.shareText(now)
            if before < Double(level) && now >= Double(level) {
                notices.append(RefreshNotice(title: name, body: "\(shown) of the devices are on target: the share reached \(level)%."))
            } else if before >= Double(level) && now < Double(level) {
                notices.append(RefreshNotice(title: name, body: "\(shown) of the devices are on target: the share dropped below \(level)%."))
            }
        }
        if rule.failedOrStuck {
            let failedBefore = Set(previous.filter { $0.category == .failed }.map(\.id))
            let stuckBefore = Set(previous.filter(isStuck).map(\.id))
            let failed = current.filter { $0.category == .failed && !failedBefore.contains($0.id) }
            let stuck = current.filter { isStuck($0) && !stuckBefore.contains($0.id) && $0.category != .failed }
            var parts: [String] = []
            if !failed.isEmpty { parts.append("\(Plural.count(failed.count, "device")) newly failed") }
            if !stuck.isEmpty { parts.append("\(Plural.count(stuck.count, "device")) newly stuck after the deadline") }
            // counts only, never device names: those stay in the app (decided 2026-11-10)
            if !parts.isEmpty {
                notices.append(RefreshNotice(title: name, body: parts.joined(separator: ", ").capitalizedFirst + "."))
            }
        }
        return notices
    }
}

/// The notification rules of the tracked Blueprints (saved under
/// `notificationRules`), asking for permission when one is turned on, and
/// sending. Demo Mode never sends: it writes what it would have sent in
/// the activity log.
@MainActor
@Observable
final class Notifier {
    nonisolated static let rulesKey = "notificationRules"

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let activityLog: ActivityLog
    private(set) var rules: [UUID: NotificationRule]
    /// Demo Mode’s rules: in memory only, never saved.
    private(set) var demoRules: [UUID: NotificationRule] = [:]
    /// Permission was refused: notifications are off in System Settings.
    private(set) var permissionProblem: String?
    /// Demo Mode: as if notifications were turned off in System Settings
    /// (the “Notifications Turned Off” Demo Situation). In memory only.
    var demoNotificationsOff = false
    /// The latest notices posted, sent or not (Demo Mode), the newest last;
    /// only the last `postedKept`, as the app may run for weeks.
    private(set) var posted: [RefreshNotice] = []
    static let postedKept = 50

    /// Asks the system for permission; tests replace it and `deliver`
    /// (under tests the defaults ask nothing and send nothing).
    @ObservationIgnored var authorize: () async -> Bool = {
        guard !TestRun.isActive else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
    /// The system’s notification setting for this app: false when turned
    /// off, true when allowed, nil when it hasn’t been asked yet. Tests
    /// replace it (under tests the default says nil).
    @ObservationIgnored var permissionStatus: () async -> Bool? = {
        guard !TestRun.isActive else { return nil }
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .denied: return false
        case .authorized, .provisional: return true
        default: return nil
        }
    }
    @ObservationIgnored var deliver: (RefreshNotice) -> Void = { notice in
        guard !TestRun.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        if let subtitle = notice.subtitle { content.subtitle = subtitle }
        content.body = notice.body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    init(defaults: UserDefaults, activityLog: ActivityLog) {
        self.defaults = defaults
        self.activityLog = activityLog
        let (saved, copy) = Self.readRules(from: defaults)
        rules = Dictionary(uniqueKeysWithValues: saved.compactMap { key, rule in UUID(uuidString: key).map { ($0, rule) } })
        if let copy {
            activityLog.recordAction("The notification rules couldn’t be read", note: "A copy of them is kept under \(copy). "
                                     + "Notifications are off until they are set again.", isWarning: true)
        }
    }

    /// The saved rules, and where a value that can’t be read was copied: as
    /// the tracked list’s, under `notificationRules.unreadable-<date and
    /// time>`, an earlier copy of the same value never made twice. Rules saved
    /// after that replace the unreadable value; the copy stays.
    nonisolated static func readRules(from defaults: UserDefaults, now: Date = .now) -> (rules: [String: NotificationRule], unreadableCopy: String?) {
        guard let value = defaults.object(forKey: rulesKey) else { return ([:], nil) }
        if let data = value as? Data, let rules = try? JSONDecoder().decode([String: NotificationRule].self, from: data) {
            return (rules, nil)
        }
        let copies = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix("\(rulesKey).unreadable") }
        if let earlier = copies.first(where: { ($0.value as? NSObject) == (value as? NSObject) }) {
            return ([:], earlier.key)
        }
        let stamp = "\(rulesKey).\(FileCopies.unreadableStamp(now))"
        var copyKey = stamp
        var number = 2
        while defaults.object(forKey: copyKey) != nil {
            copyKey = "\(stamp)-\(number)"
            number += 1
        }
        defaults.set(value, forKey: copyKey)
        return ([:], copyKey)
    }

    func rule(for id: UUID, demo: Bool) -> NotificationRule { (demo ? demoRules[id] : rules[id]) ?? NotificationRule() }

    /// Saves a rule. Turning a notification on asks for permission, but not
    /// in Demo Mode, which never sends.
    func setRule(_ rule: NotificationRule, for id: UUID, demo: Bool) async {
        let wasOn = self.rule(for: id, demo: demo).isOn
        if demo {
            demoRules[id] = rule
            return
        }
        rules[id] = rule
        save()
        guard rule.isOn, !wasOn || permissionProblem != nil else { return }
        permissionProblem = await authorize() ? nil : Self.turnedOff
    }

    static let turnedOff = "Notifications are off for Software Update Dashboard in System Settings › Notifications."
    static let savedWhileOff = "Saved. Notifications start once they’re turned on in System Settings."

    /// What the Notifications sheet says after Save: a rule that is on, saved
    /// while notifications are off in System Settings (in Demo Mode, only in
    /// the “Notifications Turned Off” Demo Situation); nil otherwise.
    func savedNote(for rule: NotificationRule?, demo: Bool) -> String? {
        guard let rule, rule.isOn, problem(demo: demo) != nil else { return nil }
        return Self.savedWhileOff
    }

    /// Why notifications don’t arrive: turned off in System Settings; in
    /// Demo Mode only in the “Notifications Turned Off” Demo Situation.
    func problem(demo: Bool) -> String? {
        demo ? (demoNotificationsOff ? Self.turnedOff : nil) : permissionProblem
    }

    /// This app’s page in System Settings › Notifications.
    static var settingsURL: URL {
        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id="
            + (Bundle.main.bundleIdentifier ?? "be.jordythery.softwareupdatedashboard"))
            ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")
    }

    /// When the Notifications sheet opens: says at once when notifications
    /// are turned off in System Settings; asks nothing. Not in Demo Mode,
    /// which never sends.
    func checkPermission(demo: Bool) async {
        guard !demo else { return }
        switch await permissionStatus() {
        case false?: permissionProblem = Self.turnedOff
        case true?: permissionProblem = nil
        case nil: break
        }
    }

    /// Forgets a Blueprint that is no longer tracked.
    func remove(_ id: UUID) {
        rules[id] = nil
        save()
    }

    /// Posts what changed between two refreshes of a tracked Blueprint.
    func post(_ notices: [RefreshNotice], demo: Bool) {
        for notice in notices {
            posted.append(notice)
            if posted.count > Self.postedKept { posted.removeFirst(posted.count - Self.postedKept) }
            if demo {
                activityLog.recordAction("Demo Mode, notification not sent: \(notice.title)" + (notice.subtitle.map { " (\($0))" } ?? ""),
                                         note: notice.body)
            } else {
                deliver(notice)
            }
        }
    }

    private func save() {
        let saved = Dictionary(uniqueKeysWithValues: rules.map { ($0.key.uuidString, $0.value) })
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.rulesKey)
    }
}
