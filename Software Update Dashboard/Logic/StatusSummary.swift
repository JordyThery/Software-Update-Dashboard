import Foundation
import JTKit

/// How many devices are in each category. Devices that aren’t measured
/// (target unknown, or status not read) are counted apart: never in the
/// total, the progress figure or the history.
nonisolated struct CategoryCounts: Sendable, Hashable, Codable {
    var counts: [StatusCategory: Int]
    /// Devices without a target (not saved).
    var targetUnknown = 0
    /// Devices whose update status couldn’t be read (not saved).
    var notRead = 0

    init(_ devices: [DeviceStatus]) {
        var counts = Dictionary(uniqueKeysWithValues: StatusCategory.measured.map { ($0, 0) })
        for device in devices where device.category.isMeasured { counts[device.category, default: 0] += 1 }
        self.counts = counts
        targetUnknown = devices.count { $0.category == .targetUnknown }
        notRead = devices.count { $0.category == .notRead }
    }

    init(counts: [StatusCategory: Int]) {
        self.counts = counts.filter { $0.key.isMeasured }
        targetUnknown = counts[.targetUnknown] ?? 0
        notRead = counts[.notRead] ?? 0
    }

    subscript(_ category: StatusCategory) -> Int {
        switch category {
        case .targetUnknown: targetUnknown
        case .notRead: notRead
        default: counts[category] ?? 0
        }
    }
    /// The measured devices.
    var total: Int { counts.values.reduce(0, +) }
    /// Whether a refresh with these counts belongs in the history: not when
    /// every device’s target was unknown (a snapshot of zero devices).
    var isWorthSaving: Bool { total > 0 || targetUnknown == 0 }
    /// Every device but the unsupported, offline and no-report ones.
    var updatable: Int { total - StatusCategory.allCases.filter(\.isExcludedFromUpdatable).map { self[$0] }.reduce(0, +) }
    /// The share of updatable devices on target, rounded down to 0.1 (whole
    /// numbers, so no rounding error): 100 only when every one is on target,
    /// and a share just under a notification level never reads as that level.
    /// Nil without any.
    var percentOnTarget: Double? {
        updatable > 0 ? Double(self[.onTarget] * 1000 / updatable) / 10 : nil
    }

    // Saved by the categories' raw values, so the history reads on as categories are added.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: Int].self)
        counts = Dictionary(uniqueKeysWithValues: StatusCategory.measured.map { ($0, raw[$0.rawValue] ?? 0) })
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(uniqueKeysWithValues: StatusCategory.measured.map { ($0.rawValue, self[$0]) }))
    }
}

/// How a refresh counts (decided 2026-12-18). Only a complete refresh is
/// saved in the history, sends notifications and becomes the one the next
/// refresh is compared with. One that isn’t complete is still shown (its
/// dashboard, the PDF and the summary say what is missing), and the
/// Overview, the sidebar and the menu bar item keep the last complete one.
nonisolated enum RefreshStanding: Equatable, Sendable {
    case complete
    /// The update status of this many devices couldn’t be read (`StatusCategory.notRead`).
    case statusNotRead(Int)
    /// No devices, where the refresh it is compared with had some: most
    /// likely a scope group that answered empty for a moment.
    case empty

    /// - Parameter before: the devices of the refresh it is compared with; nil when there is none.
    init(devices: [DeviceStatus], before: [DeviceStatus]?) {
        let notRead = devices.count { $0.category == .notRead }
        if notRead > 0 {
            self = .statusNotRead(notRead)
        } else if devices.isEmpty, let before, !before.isEmpty {
            self = .empty
        } else {
            self = .complete
        }
    }

    /// The dashboard’s line for a refresh that isn’t complete (after the
    /// warning that says which devices weren’t read); nil when complete.
    var note: String? {
        switch self {
        case .complete: nil
        case .statusNotRead: "This refresh isn’t saved in the history and sends no notifications."
        case .empty: "This refresh found no devices in the Blueprint’s scope, where the one before found some. "
            + "It isn’t saved in the history and sends no notifications. Refresh again."
        }
    }
}

/// The text summary of a refresh: counts with the change since the previous
/// one, the progress figure, the diagnoses and who needs attention.
nonisolated enum StatusSummary {
    /// The previous refresh to compare with: only one for the same target.
    static func previous(_ snapshot: HistorySnapshot?, target: String?, ruleKey: String? = nil) -> HistorySnapshot? {
        guard let snapshot, snapshot.measures(target: target, ruleKey: ruleKey) else { return nil }
        return snapshot
    }

    /// - Parameters:
    ///   - measuredAgainst: the Blueprint’s rule, e.g. “Minor updates, 14 days after their release”.
    ///   - notes: lines after the counts, e.g. a scope change or the coverage check.
    static func text(group: String, devices: [DeviceStatus], measuredAgainst: String?, previous: HistorySnapshot?,
                     staleDays: Int, date: Date = Date(), locale: Locale = .current, notes: [String] = []) -> String {
        let counts = CategoryCounts(devices)
        var lines: [String] = []
        lines.append("\(group): \(date.formatted(date: .abbreviated, time: .shortened))")
        lines.append("  Times:      this Mac’s time zone, \(ThisMacZone.name(at: date))")
        lines.append("  Devices:    \(counts.total) (\(measuredAgainst ?? "target unknown"))")
        for category in StatusCategory.measured {
            var line = "    " + category.title.padding(toLength: 14, withPad: " ", startingAt: 0)
                + String(String(repeating: " ", count: 6) + String(counts[category])).suffix(6)
            if let before = previous?.counts[category], before != counts[category] {
                let change = counts[category] - before
                line += "  (\(change > 0 ? "+" : "")\(change))"
            }
            if let note = category.note(staleDays: staleDays) { line += "  \(note)" }
            lines.append(line)
        }
        if counts.notRead > 0 {
            lines.append("  Status not read: \(Plural.count(counts.notRead, "device")) not measured, not in the counts above or the progress figure")
        }
        if counts.targetUnknown > 0 {
            lines.append("  Target unknown: \(counts.targetUnknown) \(counts.targetUnknown == 1 ? "device" : "devices") not measured, "
                         + "not in the counts above or the progress figure:")
            let reasons = Dictionary(grouping: devices.filter { $0.category == .targetUnknown }) { $0.targetReason ?? "No reason given" }
                .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            for (reason, group) in reasons {
                lines.append("    \(String(String(repeating: " ", count: 6) + String(group.count)).suffix(6))  \(reason)")
            }
        }
        if let previous {
            lines.append("  Changes since the previous refresh (\(previous.date.formatted(date: .abbreviated, time: .shortened))) in brackets.")
        }
        var progress = "  Progress:   \(counts[.onTarget]) of \(Plural.count(counts.updatable, "updatable device")) on target"
        if let percent = counts.percentOnTarget { progress += " (\(CategoryCounts.shareText(percent, locale: locale)))" }
        progress += "; updatable excludes unsupported, offline and no report"
        lines.append(progress)
        let late = devices.filter { $0.pastDeadline == true }.count
        lines.append("  Deadline:   \(late) \(late == 1 ? "device" : "devices") not on target past \(late == 1 ? "its" : "their") deadline")
        for note in notes { lines.append("  \(note)") }
        let passcodes = devices.filter {
            $0.passcodePresent == true && $0.category.isMeasured && ![.offline, .onTarget].contains($0.category)
        }.count
        lines.append("  Passcode:   \(passcodes) online \(passcodes == 1 ? "device" : "devices") not on target report a passcode")
        if let warning = StatusCategory.notReadWarning(counts.notRead) {
            lines.append("  Warning: \(warning) This refresh isn’t saved in the history.")
        }
        let diagnoses = diagnosisCounts(devices)
        if !diagnoses.isEmpty {
            lines.append("  Not on target, by diagnosis:")
            for item in diagnoses.prefix(12) {
                lines.append("    \(String(String(repeating: " ", count: 6) + String(item.count)).suffix(6))  \(item.diagnosis)")
            }
        }
        let attention = devices.filter(\.needsAttention)
        if !attention.isEmpty {
            lines.append("  Devices to check: \(attention.count) \(attention.count == 1 ? "device" : "devices")"
                         + (attention.count > 10 ? " (first 10; all in the CSV)" : ""))
            for device in attention.prefix(10) {
                lines.append("    \(device.name)  \(device.modelIdentifier)  \(device.osName) \(device.currentOS.isEmpty ? "?" : device.currentOS)"
                             + (device.targetVersion.map { " → \($0)" } ?? "") + "  \(device.diagnosis)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The diagnoses of the measured devices not on target, most common
    /// first (ties in alphabetical order).
    static func diagnosisCounts(_ devices: [DeviceStatus]) -> [(diagnosis: String, count: Int)] {
        Dictionary(grouping: devices.filter { $0.category != .onTarget && $0.category.isMeasured }, by: \.diagnosis)
            .map { (diagnosis: $0.key, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.diagnosis < $1.diagnosis }
    }
}
