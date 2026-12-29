import Foundation
import Testing
import JTKit
@testable import Software_Update_Dashboard

/// Review of 27 December 2026: only the current deadline counts (JTKit 2.3.0)
/// in the notification and the deadline table, Find a Device after an empty
/// refresh, and the Overview’s past-deadline number. Made-up devices only.
@Suite("Only the Blueprint’s current deadline counts")
struct CurrentDeadlineInTheAppTests {
    typealias Step = EarlierStepAndInstallTests

    /// 26.7.2 downloaded and left past its own deadline (9 Nov), after Apple posted 26.7.3 (due 23 Nov).
    static func lateStep(_ id: String, now: String) -> DeviceStatus {
        let status = Step.status(state: "prepared", time: "2026-11-09T23:00:00")
        var device = Sample.classify(Step.member, status, target: Step.target(status, now: now), now: now)
        device.jamfID = id
        return device
    }

    @Test("A device late for an earlier step isn’t “newly stuck after the deadline” until the current deadline has passed")
    func newlyStuck() {
        let rule = NotificationRule(failedOrStuck: true)
        let quiet = Sample.classify(Sample.iPad("1"), nil)
        let late = Self.lateStep("9", now: "2026-11-12T09:00:00")
        #expect(late.diagnosis == "26.7.2 downloaded but not installed after its deadline" && late.pastDeadline == false)
        #expect(!RefreshNotices.isStuck(late))
        #expect(RefreshNotices.between(previous: [quiet], current: [quiet, late], rule: rule, name: "B").isEmpty)
        // after 23 Nov the current deadline has passed too: now it is stuck after the deadline
        let past = Self.lateStep("9", now: "2026-11-25T12:00:00")
        #expect(past.pastDeadline == true && RefreshNotices.isStuck(past))
        #expect(RefreshNotices.between(previous: [quiet, late], current: [quiet, past], rule: rule, name: "B").map(\.body)
                == ["1 device newly stuck after the deadline."])
    }

    @Test("Deadline per Time Zone lists a device with a late earlier step at its current deadline, in one row with the rest")
    func deadlineTable() {
        let now = "2026-11-12T09:00:00"
        let late = Self.lateStep("9", now: now)
        // another Mac of the Blueprint that hasn't started: the rule's target and deadline
        let waiting = Step.status(state: "none", time: "2026-11-10T08:00:00")
        var other = Sample.classify(Step.member, waiting, target: Step.target(waiting, now: now), now: now)
        other.jamfID = "10"
        let rows = DeadlineRows.rows(DeadlineZones.zones(devices: [late, other], now: Sample.date(now)), devices: [late, other])
        #expect(rows.count == 1 && rows.first?.deviceCount == 2)
        #expect(rows.allSatisfy { $0.target?.contains("earlier step") != true })
        #expect(MajorRow.rows([late, other]).first?.pastDeadline == 0)
    }

    @Test("Help’s earlier-step topic says that only the current deadline counts")
    func help() {
        let text = HelpContent.earlierStep.paragraphs.joined(separator: " ")
        #expect(text.contains("never counts as past the deadline of an earlier step or another older version"))
        #expect(text.contains("only that version’s deadline counts"))
        #expect(!text.contains("4 hours") && !text.contains("counts as past its deadline"))
    }
}

@Suite("Find a Device after a refresh that found no devices")
struct FindDeviceAfterEmptyRefreshTests {
    @Test("Opening a device then doesn’t say that it left the Blueprint’s scope")
    func emptyRefresh() {
        let found = Sample.date("2026-11-24T06:33:00")
        let text = DeviceSearch.notShown(name: "Test iPad 2", device: "mobileDevice/2", foundIn: found, devices: [], foundNoDevices: true)
        #expect(text == "Test iPad 2 isn’t shown: the last refresh found no devices. It was in the refresh of "
                + "\(InspectFindings.moment(found)); refresh again to see it.")
        #expect(text?.contains("left the Blueprint’s scope") == false)
        #expect(DeviceSearch.notShown(name: "Test iPad 2", device: "mobileDevice/2", foundIn: nil, devices: [], foundNoDevices: true)
                == "Test iPad 2 isn’t shown: the last refresh found no devices. It was in the refresh before; refresh again to see it.")
    }

    @Test("A refresh with devices that no longer holds it still says that it left the scope; a device that is there says nothing")
    func otherRefreshes() {
        let present = Sample.classify(Sample.iPad("1"), nil)
        #expect(DeviceSearch.notShown(name: "Test iPad 2", device: "mobileDevice/2", foundIn: nil, devices: [present])
                == "Test iPad 2 isn’t in this refresh: it has left the Blueprint’s scope.")
        #expect(DeviceSearch.notShown(name: "Test iPad 1", device: present.id, foundIn: nil, devices: [present], foundNoDevices: true) == nil)
    }
}
