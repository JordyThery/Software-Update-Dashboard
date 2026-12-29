import Foundation
import Testing
import JTKit
@testable import Software_Update_Dashboard

/// Review of 27 December 2026: the Overview’s past-deadline number comes from
/// the same refresh as its other counts. Made-up devices only.
@Suite("The Overview’s past-deadline number")
struct OverviewPastDeadlineTests {
    private static func device(_ id: String, past: Bool, category: StatusCategory = .notStarted) -> DeviceStatus {
        var device = Sample.classify(Sample.iPad(id, os: "27.0.1"), nil)
        device.category = category
        device.pastDeadline = past
        return device
    }

    static let savedDate = Sample.date("2026-11-24T06:00:00")
    /// The last complete refresh: 4 devices, 1 past the deadline.
    static let saved = HistorySnapshot(date: savedDate, target: "Saved rule", devices: [
        device("1", past: false, category: .onTarget), device("2", past: true), device("3", past: false), device("4", past: false),
    ])

    @Test("An incomplete refresh gives way to the saved one for the counts and for the past-deadline number alike")
    func incompleteRefresh() throws {
        // this session's refresh couldn't read every status: 3 of its devices are past the deadline
        let session: DashboardModel.LatestCounts = (CategoryCounts([Self.device("1", past: true), Self.device("2", past: true),
                                                                    Self.device("3", past: true)]),
                                                    Sample.date("2026-11-25T06:00:00"), "Session rule", 3)
        let latest = try #require(DashboardModel.latest(session: session, incomplete: true, saved: Self.saved.entry, newestSaved: Self.saved))
        #expect(latest.counts == Self.saved.counts && latest.date == Self.savedDate && latest.rule == "Saved rule")
        // the saved refresh's own number, never the incomplete refresh's 3
        #expect(latest.pastDeadline == 1)
    }

    @Test("A complete refresh shows its own number; before the first refresh, the saved one’s")
    func completeAndSaved() throws {
        let session: DashboardModel.LatestCounts = (CategoryCounts([Self.device("1", past: true)]), Sample.date("2026-11-25T06:00:00"), "R", 1)
        let complete = try #require(DashboardModel.latest(session: session, incomplete: false, saved: Self.saved.entry, newestSaved: Self.saved))
        #expect(complete.pastDeadline == 1 && complete.rule == "R")
        let fromHistory = try #require(DashboardModel.latest(session: nil, incomplete: false, saved: Self.saved.entry, newestSaved: Self.saved))
        #expect(fromHistory.pastDeadline == 1 && fromHistory.counts == Self.saved.counts)
        // a date read back from its file is rounded to the millisecond: still the same refresh
        var reread = Self.saved.entry
        reread.date = Self.savedDate.addingTimeInterval(0.0004)
        #expect(DashboardModel.latest(session: nil, incomplete: false, saved: reread, newestSaved: Self.saved)?.pastDeadline == 1)
    }

    @Test("Without the saved refresh’s devices there is no number, rather than another refresh’s")
    func unknown() throws {
        let session: DashboardModel.LatestCounts = (CategoryCounts([Self.device("1", past: true)]), Sample.date("2026-11-25T06:00:00"), "R", 1)
        #expect(DashboardModel.latest(session: session, incomplete: true, saved: Self.saved.entry, newestSaved: nil)?.pastDeadline == nil)
        // the refresh in memory is another one than the newest entry
        var older = Self.saved.entry
        older.date = Self.savedDate.addingTimeInterval(-86_400)
        #expect(DashboardModel.latest(session: nil, incomplete: false, saved: older, newestSaved: Self.saved)?.pastDeadline == nil)
        #expect(DashboardModel.latest(session: nil, incomplete: false, saved: nil, newestSaved: nil) == nil)
    }

    @Test("A connection’s summary adds up the same numbers")
    func summary() {
        let part = ConnectionSummary.Part(counts: Self.saved.counts, date: Self.savedDate, pastDeadline: 1)
        #expect(ConnectionSummary([part, part]).pastDeadline == 2)
    }
}
