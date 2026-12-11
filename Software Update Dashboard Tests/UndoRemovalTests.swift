import Foundation
import Testing
import JTKit
@testable import Software_Update_Dashboard

/// Stop Comparing and Remove Update Start can be undone and redone.
@Suite("Undo of Stop Comparing and Remove Update Start", .serialized)
@MainActor
struct UndoRemovalTests {
    private func demoModel(_ name: String) async -> DashboardModel {
        let connections = ConnectionsModel.preview(defaults: TestFiles.defaults(name))
        connections.demo.isOn = true
        let model = DashboardModel(connections: connections, history: StatusHistory(folder: TestFiles.folder(name)))
        await eventually("the demo Blueprints are tracked") { !model.trackedBlueprints.isEmpty }
        return model
    }

    @Test("Undo puts the compared group back; Redo removes it again")
    func stopComparing() async throws {
        let model = await demoModel("undo-compare")
        let id = try #require(model.trackedBlueprints.first?.id)
        let group = GroupReference(key: .init(kind: .computer, groupID: DemoSoftwareUpdate.loanerMacGroupID), name: "Loaner Macs", isSmart: false)
        model.setCompareGroup(group, for: id)
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        model.setCompareGroup(nil, for: id, undoManager: undo, actionName: "Stop Comparing")
        undo.endUndoGrouping()
        #expect(model.tracked(id)?.compareGroup == nil)
        #expect(undo.undoActionName == "Stop Comparing")
        undo.undo()
        #expect(model.tracked(id)?.compareGroup == group)
        #expect(undo.canRedo)
        undo.redo()
        #expect(model.tracked(id)?.compareGroup == nil)
    }

    @Test("Undo puts the update start back")
    func removeUpdateStart() async throws {
        let model = await demoModel("undo-start")
        let id = try #require(model.trackedBlueprints.first?.id)
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        model.setUpdateStarted(start, for: id)
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        model.setUpdateStarted(nil, for: id, undoManager: undo, actionName: "Remove Update Start")
        undo.endUndoGrouping()
        #expect(model.tracked(id)?.updateStarted == nil)
        undo.undo()
        #expect(model.tracked(id)?.updateStarted == start)
    }
}
