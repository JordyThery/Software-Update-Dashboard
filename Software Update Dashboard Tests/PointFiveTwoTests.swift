import Foundation
import Testing
import JTKit
@testable import Software_Update_Dashboard

/// 0.5.2: an older pending version that isn’t recognized as the Blueprint’s
/// earlier step (JTKit 2.3.1), in the app: the device’s row, the
/// notification, the deadline table and Help. Made-up devices only.
@Suite("0.5.2: an older version pending is never the target")
struct OlderPendingInTheAppTests {
    typealias Step = EarlierStepAndInstallTests

    /// 26.7.2 downloaded with a deadline nobody else reported (12 Nov), while the Blueprint asks for 26.7.3 by 23 Nov.
    static func older(now: String) -> DeviceStatus {
        let status = Step.status(deadline: "2026-11-12 22:59:10 +0000", state: "prepared", time: "2026-11-13T06:55:00")
        return Sample.classify(Step.member, status, target: Step.target(status, now: now), now: now)
    }

    @Test("Measured against the Blueprint’s version and deadline; the older version is kept to show")
    func measured() {
        let device = Self.older(now: "2026-11-14T09:00:00")
        #expect(device.targetVersion == "26.7.3" && device.pastDeadline == false && device.targetFromDevice != true)
        #expect(device.earlierStepVersion == nil)
        #expect(device.olderPending?.version == "26.7.2" && device.olderPending?.lapsed == true)
        #expect(device.olderPending?.deadline == Sample.date("2026-11-12T22:59:10"))
        // the CSV gives the target that counts
        #expect(device.csvLine.contains("26.7.3,2026-11-23T23:59:00"))
    }

    @Test("Not “newly stuck after the deadline” until the Blueprint’s deadline has passed; one row in the deadline table")
    func noticesAndTable() {
        let before = Self.older(now: "2026-11-14T09:00:00")
        #expect(!RefreshNotices.isStuck(before))
        #expect(RefreshNotices.isStuck(Self.older(now: "2026-11-25T12:00:00")))
        let rows = DeadlineRows.rows(DeadlineZones.zones(devices: [before], now: Sample.date("2026-11-14T09:00:00")), devices: [before])
        #expect(rows.count == 1 && rows.first?.target == "26.7.3")
    }

    @Test("The device detail doesn’t say that this Blueprint sent it, and Help explains it")
    func texts() {
        #expect(DeadlineRow.olderVersionSource.contains("may not come from this Blueprint"))
        let targets = HelpContent.targets.paragraphs.joined(separator: " ")
        #expect(targets.contains("A pending version older than the one the Blueprint asks for is never the target"))
        #expect(HelpContent.earlierStep.paragraphs.joined(separator: " ").contains("Older version pending"))
    }

    @Test("Too little free space: Inspect’s update error links to Not Enough Free Space")
    func lowSpace() {
        #expect(HelpContent.problem(forCause: "Update error", detail: "Update failed due to low space. (2 failures)")?.id == "storage")
    }
}
