import Foundation
import JTKit

/// One row of Deadline per Time Zone as the dashboard and the PDF show it.
nonisolated struct DeadlineRow: Hashable, Identifiable {
    /// “Europe/Brussels” or “No time zone”.
    var label: String
    /// Shown when the Blueprint has more than one target, and always for a
    /// row placed by its moment (JTKit names those).
    var target: String?
    var deviceCount: Int
    /// The deadline as shown: local time, or the reported moment in this Mac’s.
    var deadline: String
    /// Why the row stands out; nil when it doesn’t (the Mac note is said once, under the table).
    var unusual: String?

    var id: String { "\(label)|\(target ?? "")|\(deadline)" }

    /// “Europe/Brussels, target 27.1”.
    var title: String { target.map { "\(label), target \($0)" } ?? label }
}

/// JTKit’s deadline zones (`DeadlineZones.zones`) as rows. Every device is
/// listed at the deadline that counts, its current target’s: a device with an
/// earlier step, also a late one, never has a row at the step’s deadline
/// (JTKit 2.3.0). JTKit names the
/// target only on rows without a time zone, so a Blueprint with several
/// targets showed rows of a named zone that looked the same. Here every row
/// names its target when there is more than one, and rows that read the same
/// (time zone, target and deadline) are one row.
nonisolated enum DeadlineRows {
    static func rows(_ zones: [DeadlineZone], devices: [DeviceStatus]) -> [DeadlineRow] {
        // a named zone’s row: the target of its devices (same zone, computed deadline, same local time)
        func target(of zone: DeadlineZone) -> String? {
            if let target = zone.target { return target }
            let targets = Set(devices.filter { $0.timeZone == zone.zone && $0.deadlineDate == nil && $0.deadlineLocal == zone.localDeadline }
                .compactMap(\.targetVersion))
            return targets.count == 1 ? targets.first : targets.isEmpty ? nil : targets.sorted().joined(separator: ", ")
        }
        let targets = zones.map(target(of:))
        let several = Set(targets.compactMap { $0 }).count > 1
        var rows: [DeadlineRow] = []
        for (zone, found) in zip(zones, targets) {
            let row = DeadlineRow(label: zone.label, target: several ? found : zone.target, deviceCount: zone.deviceCount,
                                  deadline: DeadlineZones.text(local: zone.localDeadline, reported: zone.reported) ?? "–",
                                  unusual: zone.unusual == DeadlineZones.macNote ? nil : zone.unusual)
            if let index = rows.firstIndex(where: { $0.id == row.id }) {
                rows[index].deviceCount += row.deviceCount
                rows[index].unusual = rows[index].unusual ?? row.unusual
            } else {
                rows.append(row)
            }
        }
        return rows
    }
}

/// This Mac’s time zone, named once where times are shown in it, so a report
/// read elsewhere can be read as moments: “Europe/Brussels, UTC+1”.
nonisolated enum ThisMacZone {
    static func name(_ zone: TimeZone = .current, at date: Date = Date()) -> String {
        "\(zone.identifier), \(utcOffset(zone.secondsFromGMT(for: date)))"
    }

    /// “UTC”, “UTC+1”, “UTC-3”, “UTC+5:30”.
    static func utcOffset(_ seconds: Int) -> String {
        guard seconds != 0 else { return "UTC" }
        let minutes = abs(seconds) / 60
        let text = minutes % 60 == 0 ? "\(minutes / 60)" : String(format: "%d:%02d", minutes / 60, minutes % 60)
        return "UTC\(seconds < 0 ? "-" : "+")\(text)"
    }

    /// The line under Deadline per Time Zone.
    static func deadlinesLine(_ zone: TimeZone = .current, at date: Date = Date()) -> String {
        "Deadlines reported by the devices are shown in this Mac’s time zone (\(name(zone, at: date))); computed ones in each device’s local time."
    }
}

nonisolated extension DeadlineRow {
    /// The device detail’s line under an older pending version that isn’t
    /// recognized as this Blueprint’s earlier step (JTKit 2.3.1).
    static let olderVersionSource = "Jamf doesn’t report which declaration sent it, so it may not come from this Blueprint"

    /// The device detail’s line under an earlier step, or another older
    /// version, that wasn’t installed by its own deadline. It never counts: once the Blueprint asks for a
    /// newer version, only its current deadline does (JTKit 2.3.0).
    static let missedEarlierStep = "Not installed by its deadline. Only the Blueprint’s current deadline counts"
}
