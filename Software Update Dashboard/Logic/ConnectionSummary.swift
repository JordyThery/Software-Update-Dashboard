import Foundation
import JTKit

/// What a connection’s section on the Overview says with “All Connections”:
/// its tracked Blueprints’ latest counts added up. Devices are counted per
/// Blueprint; no share is worked out across connections, as each
/// organization has its own Blueprints and targets.
nonisolated struct ConnectionSummary: Equatable {
    /// One tracked Blueprint’s latest refresh (this session’s, else the history’s).
    struct Part: Equatable {
        var counts: CategoryCounts?
        var date: Date?
        var pastDeadline = 0
        /// Its last refresh failed (a stop isn’t a failure).
        var failed = false
    }

    var blueprints: Int
    /// Blueprints with counts to show.
    var read: Int
    var onTarget: Int
    var updatable: Int
    var pastDeadline: Int
    /// Blueprints with devices that need attention (Failed or Not started).
    var needingAttention: Int
    /// Blueprints whose last refresh failed.
    var failed: Int
    /// The oldest of the Blueprints’ last reads: the section is at least this recent.
    var oldestRead: Date?

    init(_ parts: [Part]) {
        let counted = parts.compactMap(\.counts)
        blueprints = parts.count
        read = counted.count
        onTarget = counted.map { $0[.onTarget] }.reduce(0, +)
        updatable = counted.map(\.updatable).reduce(0, +)
        pastDeadline = parts.map(\.pastDeadline).reduce(0, +)
        needingAttention = counted.filter { ProgressGroup.needsAttention.count(in: $0) > 0 }.count
        failed = parts.filter(\.failed).count
        oldestRead = parts.compactMap(\.date).min()
    }

    /// e.g. “2 Blueprints · 24 of 30 updatable on target · 3 past the deadline”.
    var line: String {
        guard blueprints > 0 else { return "No tracked Blueprints" }
        var parts = [Plural.count(blueprints, "Blueprint")]
        if read == 0 {
            parts.append("not read yet")
        } else {
            parts.append("\(onTarget) of \(updatable) updatable on target")
            if pastDeadline > 0 { parts.append("\(pastDeadline) past the deadline") }
        }
        if failed > 0 { parts.append(failed == 1 ? "1 refresh failed" : "\(failed) refreshes failed") }
        return parts.joined(separator: " · ")
    }

    /// The Overview’s line across the connections in view, e.g.
    /// “3 connections · 2 Blueprints need attention · 1 connection couldn’t be read”.
    /// `unreadable`: the connections that couldn’t be read (every Blueprint of their last run failed).
    static func across(_ summaries: [ConnectionSummary], unreadable failing: Int) -> String {
        let attention = summaries.map(\.needingAttention).reduce(0, +)
        var parts = [Plural.count(summaries.count, "connection")]
        parts.append(attention == 0 ? "no Blueprint needs attention"
                     : attention == 1 ? "1 Blueprint needs attention" : "\(attention) Blueprints need attention")
        if failing > 0 { parts.append(failing == 1 ? "1 connection couldn’t be read" : "\(failing) connections couldn’t be read") }
        return parts.joined(separator: " · ")
    }
}
