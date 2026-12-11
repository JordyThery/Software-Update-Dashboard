import Foundation
import Testing
import JTKit
@testable import Software_Update_Dashboard

/// The design calls of 11 December 2026: the line under an Overview card’s
/// bar, and Find a Device’s scope.
@Suite("Design calls: Overview line and Find a Device’s scope", .serialized)
@MainActor
struct DesignCallsTests {
    private func devices(_ categories: [StatusCategory]) -> [DeviceStatus] {
        categories.enumerated().map { number, category in
            DeviceStatus(jamfID: "\(number)", isComputer: true, name: "Mac \(number)", serial: "ZZTEST\(number)", model: "", modelIdentifier: "",
                         error: "", category: category, diagnosis: "")
        }
    }

    @Test("Under a card’s bar: the groups that aren’t zero, other than on target, in the bar’s order")
    func barLine() {
        let counts = CategoryCounts(devices([.onTarget, .onTarget, .inProgress, .failed, .notStarted, .failed, .unsupported, .offline, .noReport]))
        #expect(counts.barGroupsLine == "1 updating · 3 need attention · 3 not updatable")
        #expect(CategoryCounts(devices([.onTarget, .failed])).barGroupsLine == "1 needs attention")
        #expect(CategoryCounts(devices([.noActivity, .noActivity])).barGroupsLine == "2 no activity")
        // every device on target: the card already says so, no line
        #expect(CategoryCounts(devices([.onTarget, .onTarget])).barGroupsLine == nil)
        #expect(CategoryCounts([]).barGroupsLine == nil)
    }

    @Test("With one connection in view, Find a Device starts on This Connection and names it; All Connections adds the others")
    func scopeOneInView() async throws {
        let setup = try await SeveralConnectionsSetup("find-scope-one")
        let model = setup.model
        let ownB = try setup.tracked(setup.b)
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { model.showsSeveralConnections }
        await model.refresh(ownB.id)
        setup.connections.allChoice.isChosen = false
        await eventually("only A") { !model.showsSeveralConnections }

        #expect(model.offersFindScope)
        #expect(model.findScopeStart == .thisConnection)
        #expect(model.findConnectionID == setup.a.id)
        #expect(model.findHint(.thisConnection) == "Searches the last refresh of every tracked Blueprint in Organization A; nothing is read from Jamf.")
        #expect(model.findHint(.allConnections) == "Searches the last refresh of every tracked Blueprint in all connections; nothing is read from Jamf.")
        #expect(model.searchSources(.thisConnection).allSatisfy { $0.tracked.connectionID == setup.a.id })
        #expect(model.canSearchOtherConnections)
        let others = await model.otherConnectionsSources()
        #expect(others.contains { $0.tracked.id == ownB.id && !$0.devices.isEmpty })
    }

    @Test("With All Connections in view, Find a Device starts on All Connections; This Connection is the connection in use")
    func scopeAllInView() async throws {
        let setup = try await SeveralConnectionsSetup("find-scope-all")
        let model = setup.model
        setup.connections.allChoice.isChosen = true
        await eventually("both in view") { model.showsSeveralConnections }
        await model.refreshAll()

        #expect(model.findScopeStart == .allConnections)
        #expect(model.findConnectionID == setup.a.id)
        let serial = try #require(model.results[try setup.tracked(setup.a).id]?.devices.first?.serial)
        let all = DeviceSearch.matches(serial, in: model.searchSources(.allConnections))
        let this = DeviceSearch.matches(serial, in: model.searchSources(.thisConnection))
        #expect(Set(all.compactMap(\.connectionName)) == ["Organization A", "Organization B"])
        #expect(Set(this.compactMap(\.connectionName)) == ["Organization A"])
    }

    @Test("Demo Mode starts Find a Device on its organization in view, named, with the scope offered")
    func demoScopeStart() async {
        let connections = ConnectionsModel.preview(defaults: TestFiles.defaults("find-scope-single"))
        connections.demo.isOn = true
        let model = DashboardModel(connections: connections, history: StatusHistory(folder: TestFiles.folder("find-scope-single")))
        // Demo Mode has two organizations: the scope is offered there too
        #expect(model.offersFindScope)
        #expect(model.findScopeStart == .thisConnection)
        #expect(model.findHint(.thisConnection).contains("in Contoso"))
    }

    @Test("Demo Mode: All Connections from one organization also searches the other’s refreshes read this session")
    func demoOtherOrganization() async throws {
        let connections = ConnectionsModel.preview(defaults: TestFiles.defaults("find-scope-demo"))
        connections.demo.isOn = true
        let model = DashboardModel(connections: connections, history: StatusHistory(folder: TestFiles.folder("find-scope-demo")))
        let europe = Connection.demoJamfPlatformEurope.id
        connections.demoChoice.isAllChosen = true
        await eventually("both demo organizations in view") { model.connectionIDsInView.count == 2 }
        await model.refreshAll()
        connections.demoChoice.isAllChosen = false
        await eventually("one organization") { model.connectionIDsInView.count == 1 }

        #expect(model.canSearchOtherConnections)
        let others = await model.otherConnectionsSources()
        #expect(!others.isEmpty && others.allSatisfy { $0.tracked.connectionID == europe })
        #expect(others.contains { !$0.devices.isEmpty })
        #expect(Set(others.compactMap(\.connectionName)) == ["Contoso Europe (Demo)"])
    }
}
