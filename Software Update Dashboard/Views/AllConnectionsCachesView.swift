import JTKit
import SwiftUI

/// Content Caches with All Connections: a section per connection (its health
/// summary and caching Blueprints, or how far its sweep is), then one table
/// of every cache with a Connection column. Caches belong to a connection:
/// “No caching Blueprint” is decided within each one. Read only.
struct AllConnectionsCachesView: View {
    @Bindable var model: DashboardModel
    @State private var selection: ConnectionCacheRow.ID?
    @State private var sortOrder = [KeyPathComparator(\ConnectionCacheRow.healthRank, order: .reverse)]

    /// The page’s filter: the toolbar’s and the View menu’s, as with one connection.
    private var filter: CacheFilter { model.caches.filter }

    private var rows: [ConnectionCacheRow] {
        let narrowed = siteFilterID
        return model.connectionIDsInView.flatMap { id in
            let caches = model.cachesModel(for: id)
            let name = model.connectionName(id)
            return (caches.latest?.caches ?? []).filter { row in
                switch filter {
                case .all: true
                case .attention: row.health.level != .ok
                case .unplanned: row.isUnplanned
                }
            }
            .filter { row in caches.siteFilter.map { $0.site == row.site } ?? true }
            // a site chosen on a Blueprint is that connection’s: the other connections’ caches step aside
            .filter { _ in narrowed.map { $0 == id } ?? true }
            .map { ConnectionCacheRow(connectionID: id, connectionName: name, row: $0) }
        }
        .sorted(using: sortOrder)
    }

    private var selected: ConnectionCacheRow? { selection.flatMap { id in rows.first { $0.id == id } } }

    /// The connection whose site the table is narrowed to.
    private var siteFilterID: UUID? {
        model.connectionIDsInView.first { model.cachesModel(for: $0).siteFilter != nil }
    }

    /// A site chosen from a Blueprint’s “by site” line, and its connection’s name.
    private var siteFilter: (site: SiteFilter, connection: String)? {
        for id in model.connectionIDsInView {
            if let site = model.cachesModel(for: id).siteFilter { return (site, model.connectionName(id)) }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(model.connectionIDsInView, id: \.self) { id in
                        ConnectionCachesSection(model: model, connectionID: id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 360)
            HStack(alignment: .firstTextBaseline) {
                Text("Caches").font(.headline).accessibilityAddTraits(.isHeader)
                if let siteFilter {
                    // from a Blueprint’s “by site” line: say so, and how to see them all
                    Text("in \(siteFilter.site.name) (\(siteFilter.connection))").foregroundStyle(.secondary)
                    Button("Show All Sites") {
                        for id in model.connectionIDsInView { model.cachesModel(for: id).siteFilter = nil }
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                Text("\(rows.count) of \(Plural.count(model.cacheCount, "cache"))").foregroundStyle(.secondary).monospacedDigit()
            }
            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("Connection", value: \.connectionName) { Text($0.connectionName) }
                    .width(min: 100, ideal: 140)
                TableColumn("Health", value: \.healthRank) { item in
                    CacheHealthLabel(level: item.row.health.level)
                        .help(item.row.health.reasons.joined(separator: "\n"))
                }
                .width(min: 80, ideal: 90)
                TableColumn("Mac", value: \.name) { item in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.row.name)
                        if item.row.isUnplanned { Text("No caching Blueprint").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .width(min: 120, ideal: 150)
                TableColumn("Site", value: \.siteText) { Text($0.siteText) }
                    .width(min: 80, ideal: 110)
                TableColumn("Last Contact", value: \.contactSort) { item in
                    Text(item.row.lastContact.map { $0.formatted(.relative(presentation: .named)) } ?? "–")
                        .help(item.row.lastContact?.formatted(date: .abbreviated, time: .shortened) ?? "")
                }
                .width(min: 90, ideal: 110)
                TableColumn("Used", value: \.usedSort) { item in
                    Text(item.row.limit.map { "\(bytesText(item.row.used)) of \(bytesText($0))" } ?? bytesText(item.row.used)).monospacedDigit()
                }
                .width(min: 110, ideal: 140)
                TableColumn("Served", value: \.servedSort) { Text(bytesText($0.row.savings.served)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
                TableColumn("Saved", value: \.savedSort) { Text(bytesText($0.row.savings.saved)).monospacedDigit() }
                    .width(min: 70, ideal: 90)
            }
            .overlay {
                if rows.isEmpty && model.cacheCount > 0 {
                    NoMatchingCaches(filter: filter) {
                        model.caches.filter = .all
                        for id in model.connectionIDsInView { model.cachesModel(for: id).siteFilter = nil }
                    }
                }
            }
        }
        .padding(20)
        .navigationTitle("Content Caches")
        .navigationSubtitle("All Connections")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Show", selection: Binding(get: { model.caches.filter }, set: { model.caches.filter = $0 })) {
                    ForEach(CacheFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(model.cacheCount == 0)
            }
            ToolbarItem {
                if model.isSweepingCaches {
                    Button {
                        model.stopCacheSweeps()
                    } label: {
                        Label("Stop Refresh", systemImage: "stop.fill")
                    }
                    .help("Stop reading the content caches from Jamf")
                } else {
                    Button {
                        model.startCacheSweeps()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .help("Read every connection’s content caches from Jamf again")
                }
            }
        }
        // read on first open, the connections never read yet; not tied to the view (Stop ends it)
        .onAppear {
            let unread = model.connectionIDsInView.filter { id in
                let caches = model.cachesModel(for: id)
                return caches.latest == nil && caches.error == nil && !caches.isSweeping
            }
            if !unread.isEmpty { Task { await model.sweepCaches(of: unread) } }
        }
        .inspector(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selection = nil } })) {
            if let selected {
                CacheDetailView(model: model, row: selected.row, source: model.cachesModel(for: selected.connectionID))
                    .inspectorColumnWidth(min: 320, ideal: 380, max: 520)
            }
        }
    }
}

/// One connection on the All Connections caches page.
struct ConnectionCachesSection: View {
    let model: DashboardModel
    let connectionID: UUID

    private var name: String { model.connectionName(connectionID) }

    var body: some View {
        let caches = model.cachesModel(for: connectionID)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(model.connectionName(connectionID), systemImage: "building.2")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if let latest = caches.latest {
                    Text("Read \(latest.date.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
                }
                Spacer()
                if caches.isSweeping {
                    ProgressView().controlSize(.small)
                    Text(caches.progress?.text ?? "Reading from Jamf…").font(.callout).foregroundStyle(.secondary)
                    Button("Stop") { caches.stop() }
                        .accessibilityLabel("Stop Reading the Content Caches of \(name)")
                        .accessibilityInputLabels(["Stop", "Stop \(name)"])
                } else {
                    let title = caches.latest == nil ? "Read Content Caches" : "Refresh"
                    Button(title) { Task { await caches.sweepAnnouncing() } }
                        .accessibilityLabel("\(title == "Refresh" ? "Refresh the Content Caches of" : "Read the Content Caches of") \(name)")
                        .accessibilityInputLabels([title, "\(title) \(name)"])
                }
            }
            if let error = caches.error, error != DashboardModel.stopped {
                WarningLabel("Couldn’t be read: \(error)").font(.callout).fixedSize(horizontal: false, vertical: true)
            } else if caches.error == DashboardModel.stopped, let latest = caches.latest {
                // as on one connection’s page: a stop is the user’s own choice, not an error
                Text("You stopped the refresh. Showing the sweep of \(latest.date.formatted(date: .abbreviated, time: .shortened)).")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if let problem = caches.saveProblem {
                WarningLabel("The last sweep couldn’t be saved on this Mac, so the trend keeps it only until the app quits: \(problem)")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if let latest = caches.latest {
                if latest.caches.isEmpty && latest.blueprints.isEmpty {
                    Text("No Mac’s inventory in Jamf says content caching is activated.").foregroundStyle(.secondary)
                } else {
                    CachesSummary(record: latest)
                    ForEach(latest.problems, id: \.self) { WarningLabel($0).font(.callout) }
                    if !latest.blueprints.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                            ForEach(latest.blueprints) { CachingBlueprintCard(blueprint: $0) }
                        }
                    }
                }
            } else if !caches.isSweeping && caches.error == nil {
                Text("Not read yet.").foregroundStyle(.secondary)
            }
        }
    }
}

/// A cache with its connection: cache IDs repeat across tenants.
struct ConnectionCacheRow: Identifiable {
    let connectionID: UUID
    let connectionName: String
    let row: CacheRow

    var id: String { "\(connectionID.uuidString)|\(row.id)" }
    var healthRank: Int { row.healthRank }
    var name: String { row.name }
    var siteText: String { row.siteText }
    var contactSort: Date { row.contactSort }
    var usedSort: Int64 { row.usedSort }
    var servedSort: Int64 { row.servedSort }
    var savedSort: Int64 { row.savedSort }
}
