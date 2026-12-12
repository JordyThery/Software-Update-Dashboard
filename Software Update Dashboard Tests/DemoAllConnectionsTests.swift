import Foundation
import Testing
import JTKit
@testable import Software_Update_Dashboard

/// Demo Mode with its two organizations, Contoso (Demo) and Contoso Europe
/// (Demo): All Connections, their own samples, and the Demo Situation
/// “One Connection Can’t Be Read”.
@Suite("Demo Mode: All Connections", .serialized)
@MainActor
struct DemoAllConnectionsTests {
    private func demoModel(_ name: String) -> DashboardModel {
        let connections = ConnectionsModel.preview(defaults: TestFiles.defaults(name))
        connections.demo.isOn = true
        return DashboardModel(connections: connections, history: StatusHistory(folder: TestFiles.folder(name)))
    }

    private func chooseAll(_ model: DashboardModel) async {
        model.connections.demoChoice.isAllChosen = true
        await eventually("both demo organizations in view") { model.connectionIDsInView.count == 2 }
    }

    private let contoso = Connection.demoJamfPlatform.id
    private let europe = Connection.demoJamfPlatformEurope.id

    @Test("Two demo organizations; one in view until All Connections (Demo) is chosen")
    func twoOrganizations() async {
        let model = demoModel("demo-all-two")
        #expect(model.connections.demoChoice.connections.map(\.id) == [contoso, europe])
        #expect(model.savedConnectionCount == 2)
        #expect(model.connectionIDsInView == [contoso])
        #expect(!model.connections.usesAll)
        await chooseAll(model)
        #expect(model.connections.usesAll)
        #expect(model.connectionIDsInView == [contoso, europe])
    }

    @Test("Each organization reads its own Blueprints from its own server; the Mac update’s name is the same in both")
    func ownSamples() async throws {
        let model = demoModel("demo-all-read")
        await chooseAll(model)
        await model.refreshAll()
        let mine = model.trackedBlueprints(of: contoso)
        let theirs = model.trackedBlueprints(of: europe)
        #expect(mine.map(\.blueprintName) == ["Contoso – iPad Update", "Contoso – Mac Update"])
        #expect(theirs.map(\.blueprintName) == ["Contoso Europe – iPad Update", "Contoso – Mac Update"])
        #expect(Set(mine.map(\.id)).isDisjoint(with: theirs.map(\.id)))
        for tracked in mine + theirs {
            #expect(model.results[tracked.id] != nil, "\(tracked.blueprintName) is read")
            #expect(model.errors[tracked.id] == nil)
        }
        // Contoso Europe’s devices only under Contoso Europe
        let europeMac = try #require(model.results[theirs[1].id])
        let contosoMac = try #require(model.results[mine[1].id])
        #expect(europeMac.devices.allSatisfy { $0.serial.hasPrefix("ZZDEMOE") })
        #expect(contosoMac.devices.allSatisfy { !$0.serial.hasPrefix("ZZDEMOE") })
        #expect(europeMac.devices.count == 4)
        // each has its own sample history
        #expect(!model.snapshots(theirs[0].id).isEmpty && !model.snapshots(mine[0].id).isEmpty)
        #expect(!model.acrossConnections.contains("couldn’t be read"))
    }

    @Test("A connection’s caches are never another’s, also asked for right after it comes into view")
    func neverAnothersCaches() async {
        let model = demoModel("demo-all-early")
        model.connections.demoChoice.isAllChosen = true
        // straight away, before the model has made Contoso Europe’s caches
        #expect(model.cachesModel(for: europe) !== model.caches)
        #expect(model.cachesModel(for: europe) === model.cachesModel(for: europe))
        let early = model.cachesModel(for: europe)
        await eventually("Contoso Europe’s caches are made") { model.connectionCaches[europe] != nil }
        #expect(model.connectionCaches[europe] === early, "the one asked for early is kept")
    }

    @Test("Contoso Europe’s content caches and trend are its own")
    func ownCaches() async throws {
        let model = demoModel("demo-all-caches")
        await chooseAll(model)
        let europeCaches = model.cachesModel(for: europe)
        await europeCaches.sweep()
        let latest = try #require(europeCaches.latest)
        #expect(Set(latest.caches.map(\.id)) == ["401", "403"])
        #expect(Set(europeCaches.trend.map(\.cacheID)).isSubset(of: ["401", "403"]))
        let contosoCaches = model.cachesModel(for: contoso)
        await contosoCaches.sweep()
        #expect(Set(contosoCaches.trend.map(\.cacheID)).isDisjoint(with: ["401", "403"]))
    }

    @Test("One Connection Can’t Be Read: Contoso Europe’s section fails with Try Again, Contoso is read; Sample Data reads both again")
    func oneUnreadable() async throws {
        let model = demoModel("demo-all-unreadable")
        await chooseAll(model)
        await model.setDemoSituation(.oneConnectionUnreadable)
        #expect(model.connections.demo.jamfPlatformEuropeServer.isUnreachable)
        #expect(!model.connections.demo.jamfPlatformServer.isUnreachable)
        let failure = try #require(model.connectionFailure(europe))
        #expect(!failure.isEmpty && !failure.contains("HTTP"))
        #expect(model.connectionFailure(contoso) == nil)
        #expect(model.trackedBlueprints(of: contoso).allSatisfy { model.results[$0.id] != nil })
        #expect(model.acrossConnections.contains("1 connection couldn’t be read"))

        await model.setDemoSituation(.sampleData)
        #expect(!model.connections.demo.jamfPlatformEuropeServer.isUnreachable)
        #expect(model.connectionFailure(europe) == nil)
        #expect(model.trackedBlueprints(of: europe).allSatisfy { model.results[$0.id] != nil })
    }

    @Test("Leaving Demo Mode turns the switch off again")
    func leavingResets() async {
        let model = demoModel("demo-all-leave")
        await chooseAll(model)
        await model.setDemoSituation(.oneConnectionUnreadable)
        model.connections.demo.isOn = false
        await eventually("the demo situation is reset") { model.demoSituation == .sampleData }
        #expect(!model.connections.demo.jamfPlatformEuropeServer.isUnreachable)
    }

    @Test("Server Time Zone Set Wrong is Contoso’s only")
    func timeZoneContosoOnly() async {
        let model = demoModel("demo-all-zone")
        await chooseAll(model)
        await model.setDemoSituation(.serverTimeZoneWrong)
        #expect(model.connections.serverTimeZone(for: contoso).identifier == DashboardModel.demoWrongServerTimeZone)
        #expect(model.connections.serverTimeZone(for: europe).secondsFromGMT() == 0)
        #expect(!model.connections.serverTimeZoneLooksWrong(for: europe))
    }
}
