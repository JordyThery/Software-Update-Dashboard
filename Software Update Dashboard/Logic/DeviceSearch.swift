import Foundation
import JTKit

/// Find a Device: a device by serial number or name across the tracked
/// Blueprints, from each one’s last refresh (this session’s, else the
/// newest in its history). Sends nothing to Jamf.
nonisolated enum DeviceSearch {
    /// Where Find a Device searches, when there is more than one connection.
    enum Scope: String, CaseIterable, Sendable, Identifiable {
        case thisConnection = "This Connection"
        case allConnections = "All Connections"
        var id: String { rawValue }
    }

    /// The line under Find a Device’s field, naming the scope: one
    /// connection by name, or all of them (nil).
    static func hint(connection: String?) -> String {
        "Searches the last refresh of every tracked Blueprint in \(connection ?? "all connections"); nothing is read from Jamf."
    }

    struct Source: Sendable {
        var tracked: TrackedBlueprint
        var devices: [DeviceStatus]
        /// When that refresh was read.
        var date: Date?
        /// Its connection’s name, when several are searched.
        var connectionName: String? = nil
    }

    struct Match: Sendable, Hashable, Identifiable {
        var trackedID: UUID
        var blueprintName: String
        var device: DeviceStatus
        var date: Date?
        /// Its connection’s name, when several are searched: the same serial
        /// in two organizations is listed for each (a device that moved).
        var connectionName: String? = nil

        /// A device in several tracked Blueprints is listed once per Blueprint.
        var id: String { "\(trackedID.uuidString)|\(device.id)" }
    }

    /// What the device list says when a device Find a Device opened isn’t in
    /// the Blueprint’s refresh any more (it refreshed since, and the device
    /// had left its scope); nil while it is there.
    ///
    /// `foundNoDevices`: the refresh found no devices where the one before
    /// had some (`RefreshStanding.empty`). Find a Device then searched the
    /// last complete refresh, and nothing says the device left the scope:
    /// the list is empty because the refresh is.
    static func notShown(name: String, device: String, foundIn: Date?, devices: [DeviceStatus],
                         foundNoDevices: Bool = false) -> String? {
        guard !devices.contains(where: { $0.id == device }) else { return nil }
        if foundNoDevices {
            return "\(name) isn’t shown: the last refresh found no devices. It was in the refresh"
                + (foundIn.map { " of \(InspectFindings.moment($0))" } ?? " before") + "; refresh again to see it."
        }
        return "\(name) isn’t in this refresh: it has left the Blueprint’s scope"
            + (foundIn.map { " since the refresh of \(InspectFindings.moment($0))" } ?? "") + "."
    }

    /// Devices whose serial number or name contains the text (ignoring case
    /// and spaces around it); an exact serial number first, then by name and
    /// Blueprint. Nothing for an empty text.
    static func matches(_ text: String, in sources: [Source]) -> [Match] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let found = sources.flatMap { source in
            source.devices
                .filter { $0.serial.localizedCaseInsensitiveContains(query) || $0.name.localizedCaseInsensitiveContains(query) }
                .map { Match(trackedID: source.tracked.id, blueprintName: source.tracked.blueprintName, device: $0, date: source.date,
                             connectionName: source.connectionName) }
        }
        return found.sorted { one, two in
            let exactOne = one.device.serial.caseInsensitiveCompare(query) == .orderedSame
            let exactTwo = two.device.serial.caseInsensitiveCompare(query) == .orderedSame
            if exactOne != exactTwo { return exactOne }
            if one.device.name != two.device.name { return one.device.name.localizedStandardCompare(two.device.name) == .orderedAscending }
            return one.blueprintName.localizedStandardCompare(two.blueprintName) == .orderedAscending
        }
    }
}
