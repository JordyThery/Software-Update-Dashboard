import Foundation
import Testing
import JTKit
@testable import Software_Update_Dashboard

/// Find a Device searches a saved refresh with its unmeasured devices, and
/// skips a refresh that found no devices. Made-up devices and Demo Mode only.
@Suite("Find a Device: saved refreshes", .serialized)
@MainActor
struct FindDeviceSavedRefreshTests {
    private func device(_ serial: String, _ category: StatusCategory) -> DeviceStatus {
        var device = Sample.classify(Sample.iPad(serial, os: "27.0.1"), nil)
        device.category = category
        return device
    }

    /// The serial the sample helper gives a made-up device.
    private func serial(_ name: String) -> String { device(name, .onTarget).serial }

    @Test("A saved refresh keeps its unmeasured devices apart: out of the counts, in the search")
    func unmeasuredKept() throws {
        let measured = device("M-1", .onTarget)
        let unknown = device("U-1", .targetUnknown)
        let snapshot = HistorySnapshot(date: Sample.now, target: "T", devices: [measured, unknown])
        #expect(snapshot.devices.map(\.serial) == [serial("M-1")])
        #expect(snapshot.counts.total == 1)
        #expect(snapshot.unmeasured?.map(\.serial) == [serial("U-1")])
        #expect(Set(snapshot.searchableDevices.map(\.serial)) == [serial("M-1"), serial("U-1")])
        // nothing unmeasured: nothing extra saved
        #expect(HistorySnapshot(date: Sample.now, target: "T", devices: [measured]).unmeasured == nil)
        // saved and read back
        let decoded = try JSONDecoder().decode(HistorySnapshot.self, from: try JSONEncoder().encode(snapshot))
        #expect(decoded.unmeasured?.map(\.serial) == [serial("U-1")])
        // a refresh saved before they were kept still reads
        var object = try #require(try JSONSerialization.jsonObject(with: try JSONEncoder().encode(snapshot)) as? [String: Any])
        object["unmeasured"] = nil
        let older = try JSONDecoder().decode(HistorySnapshot.self, from: try JSONSerialization.data(withJSONObject: object))
        #expect(older.unmeasured == nil && older.searchableDevices.map(\.serial) == [serial("M-1")])
    }

    @Test("A Target unknown device is found in a saved refresh")
    func targetUnknownFoundInSaved() async throws {
        let folder = TestFiles.folder("find-unmeasured")
        let first = Self.demo("find-unmeasured-1", history: StatusHistory(folder: folder))
        let mac = try #require(first.trackedBlueprints.first { $0.blueprintName.contains("Mac") })
        await first.refresh(mac.id)
        let unknown = try #require(first.results[mac.id]?.devices.first { $0.category == .targetUnknown })
        // a later start: nothing refreshed yet, so the newest saved refresh is searched
        let later = Self.demo("find-unmeasured-2", history: StatusHistory(folder: folder))
        await later.loadHistory()
        #expect(later.results[mac.id] == nil)
        let matches = DeviceSearch.matches(unknown.serial, in: later.searchSources())
        #expect(matches.contains { $0.device.id == unknown.id && $0.device.category == .targetUnknown })
    }

    @Test("After a refresh that found no devices, the saved refresh is searched")
    func emptyRefreshGivesWay() {
        let saved = HistorySnapshot(date: Sample.now, target: "T", devices: [device("M-1", .onTarget), device("U-1", .targetUnknown)])
        let later = Sample.now.addingTimeInterval(3_600)
        let empty = (devices: [DeviceStatus](), date: later)
        let found = DashboardModel.searched(session: empty, standing: .empty, saved: saved)
        #expect(Set(found.devices.map(\.serial)) == [serial("M-1"), serial("U-1")] && found.date == Sample.now)
        // nothing saved to fall back on: the empty refresh itself
        #expect(DashboardModel.searched(session: empty, standing: .empty, saved: nil).date == later)
        // a complete refresh, or one with unread status reports, is searched as it is: it holds every device
        let full = (devices: [device("M-1", .onTarget), device("N-1", .notRead)], date: later)
        #expect(DashboardModel.searched(session: full, standing: .statusNotRead(1), saved: saved).devices.count == 2)
        #expect(DashboardModel.searched(session: full, standing: .complete, saved: saved).date == later)
        // no refresh in this session: the saved one
        #expect(DashboardModel.searched(session: nil, standing: nil, saved: saved).devices.count == 2)
        #expect(DashboardModel.searched(session: nil, standing: nil, saved: nil).devices.isEmpty)
    }

    private static func demo(_ name: String, history: StatusHistory) -> DashboardModel {
        let connections = ConnectionsModel.preview(defaults: TestFiles.defaults(name))
        connections.demo.isOn = true
        return DashboardModel(connections: connections, history: history)
    }
}

/// A beta build of the target’s own version isn’t on target (JTKit 2.1.0);
/// the history marks where the rules changed.
@Suite("Beta build of the target version")
struct SeedOfTargetTests {
    @Test("A seed build of the target version isn’t on target; the release build is; the rules number moved")
    func seedOfTarget() {
        let seed = Sample.status([("device.operating-system.version", "27.0.1"), ("device.operating-system.build-version", "24A5340c"),
                                  ("softwareupdate.install-state", "none")])
        let release = Sample.status([("device.operating-system.version", "27.0.1"), ("device.operating-system.build-version", "24A340"),
                                     ("softwareupdate.install-state", "none")])
        #expect(Sample.classify(Sample.iPad("1", os: "27.0.1"), seed).category != .onTarget)
        #expect(Sample.classify(Sample.iPad("2", os: "27.0.1"), release).category == .onTarget)
        #expect(HistorySnapshot.currentRules == 5)
        #expect(HelpContent.categories.paragraphs.contains { $0.contains("A beta build of the target version itself doesn’t count") })
    }
}

@Suite("No activity explained")
struct NoActivityTextTests {
    @Test("The chart’s No activity also covers a device that checks in without a new status report")
    func noActivityText() {
        #expect(ProgressGroup.noActivity.explanation.contains("checking in without a new report"))
    }
}

@Suite("A missed earlier-step deadline")
struct MissedEarlierStepTextTests {
    @Test("The device detail says the earlier deadline was missed, and whether it counts")
    func missedText() {
        #expect(DeadlineRow.missedEarlierStep(countsAsPast: true).contains("counts as past its deadline"))
        let notCounted = DeadlineRow.missedEarlierStep(countsAsPast: false)
        #expect(notCounted.hasPrefix("Not installed by its deadline") && notCounted.contains("current deadline counts"))
        #expect(!notCounted.contains("counts as past"))
    }
}
