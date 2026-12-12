import JTKit
import SwiftUI

/// Content Caches with All Connections: a line per connection (its health
/// counts, opening to its caching Blueprints, or how far its sweep is), then
/// the caches table of one connection’s page with a Connection column. Caches belong to a connection:
/// “No caching Blueprint” is decided within each one. Read only.
struct AllConnectionsCachesView: View {
    @Bindable var model: DashboardModel
    @State private var selection: ConnectionCacheRow.ID?
    @State private var sortOrder = [KeyPathComparator(\ConnectionCacheRow.healthRank, order: .reverse)]
    /// The connections opened to their caching Blueprints, and those closed
    /// (with several connections every one starts closed).
    @State private var expanded: [UUID: Bool] = [:]
    @State private var sectionsHeight: CGFloat = 0
    @State private var pageHeight: CGFloat = 600

    private func expansion(of id: UUID) -> Binding<Bool> {
        Binding(get: { expanded[id] ?? (model.connectionIDsInView.count < 2) }, set: { expanded[id] = $0 })
    }

    /// The page’s filter: the Caches row’s and the View menu’s, as with one connection.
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
            .map { ConnectionCacheRow(row: $0, connectionID: id, connectionName: name) }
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
            // a compact line per connection, opening to its caching Blueprints;
            // as tall as they are, at most half the page, so the table keeps its room
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(model.connectionIDsInView, id: \.self) { id in
                        ConnectionCachesSection(model: model, connectionID: id, isExpanded: expansion(of: id))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sectionsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(sectionsHeight, max(120, pageHeight / 2)))
            CachesHeaderRow(count: "\(rows.count) of \(Plural.count(model.cacheCount, "cache"))",
                            filter: Binding(get: { model.caches.filter }, set: { model.caches.filter = $0 }),
                            hasCaches: model.cacheCount > 0) {
                if let siteFilter {
                    // from a Blueprint’s “by site” line: say so, and how to see them all
                    Text("in \(siteFilter.site.name) (\(siteFilter.connection))").foregroundStyle(.secondary)
                    Button("Show All Sites") {
                        for id in model.connectionIDsInView { model.cachesModel(for: id).siteFilter = nil }
                    }
                    .buttonStyle(.link)
                }
            }
            CachesTable(rows: rows, showsConnection: true, selection: $selection, sortOrder: $sortOrder)
                .overlay {
                    if rows.isEmpty && model.cacheCount > 0 {
                        NoMatchingCaches(filter: filter) {
                            model.caches.filter = .all
                            for id in model.connectionIDsInView { model.cachesModel(for: id).siteFilter = nil }
                        }
                    }
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageHeight = $0 }
        .padding(20)
        .navigationTitle("Content Caches")
        .navigationSubtitle("All Connections")
        .toolbar {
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
                CacheDetailView(model: model, row: selected.row, source: selected.connectionID.map { model.cachesModel(for: $0) })
                    .inspectorColumnWidth(min: 320, ideal: 380, max: 520)
            }
        }
    }
}

/// One connection on the All Connections caches page: one line with its
/// name, health counts, when it was read and Refresh or Stop, opening to its
/// caching Blueprints. What went wrong stays under the line, open or closed.
struct ConnectionCachesSection: View {
    let model: DashboardModel
    let connectionID: UUID
    @Binding var isExpanded: Bool

    private var name: String { model.connectionName(connectionID) }

    var body: some View {
        let caches = model.cachesModel(for: connectionID)
        VStack(alignment: .leading, spacing: 6) {
            if let latest = caches.latest, !(latest.caches.isEmpty && latest.blueprints.isEmpty) {
                DisclosureGroup(isExpanded: $isExpanded) {
                    details(latest)
                        .padding(.top, 6)
                } label: {
                    line(caches)
                }
            } else {
                line(caches)
                if let latest = caches.latest, latest.caches.isEmpty && latest.blueprints.isEmpty {
                    Text("No Mac’s inventory in Jamf says content caching is activated.").font(.callout).foregroundStyle(.secondary)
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
                ForEach(latest.problems, id: \.self) { WarningLabel($0).font(.callout) }
            }
        }
    }

    /// Name, health counts, Read …, and Refresh or Stop.
    private func line(_ caches: CachesModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Label(name, systemImage: "building.2")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let latest = caches.latest, !latest.caches.isEmpty {
                HealthCounts(record: latest)
            }
            if let latest = caches.latest {
                Text("Read \(latest.date.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
            } else if !caches.isSweeping && caches.error == nil {
                Text("Not read yet").foregroundStyle(.secondary)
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
    }

    /// Opened: Macs read, the caches without a caching Blueprint, and the caching Blueprints.
    private func details(_ latest: CacheSweepRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let unplanned = latest.unplanned.count
            Text("\(Plural.count(latest.computersRead, "Mac")) read"
                 + (unplanned > 0 ? " · \(Plural.count(unplanned, "cache")) \(unplanned == 1 ? "has" : "have") no caching Blueprint" : ""))
                .font(.callout).foregroundStyle(.secondary)
            if latest.blueprints.isEmpty {
                Text("No caching Blueprint.").font(.callout).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                    ForEach(latest.blueprints) { CachingBlueprintCard(blueprint: $0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A connection’s caches per health, compact: a symbol and a count each.
struct HealthCounts: View {
    let record: CacheSweepRecord

    var body: some View {
        HStack(spacing: 10) {
            ForEach(CacheHealthLevel.allCases, id: \.self) { level in
                let count = record.caches.filter { $0.health.level == level }.count
                HStack(spacing: 3) {
                    Image(systemName: level.systemImage).foregroundStyle(level.color)
                    Text("\(count)").monospacedDigit()
                }
                .help("\(level.title): \(Plural.count(count, "cache"))")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(level.title): \(Plural.count(count, "cache"))")
            }
        }
    }
}

/// The row above the caches table: “Caches”, what narrows it (a site),
/// the filter and the count; the filter moves under it when the window is
/// too narrow for one line.
struct CachesHeaderRow<Narrowing: View>: View {
    let count: String
    @Binding var filter: CacheFilter
    let hasCaches: Bool
    @ViewBuilder let narrowing: Narrowing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                title
                Spacer()
                picker
                countText
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    title
                    Spacer()
                    countText
                }
                picker
            }
        }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Caches").font(.headline).accessibilityAddTraits(.isHeader)
            narrowing
        }
    }

    private var picker: some View {
        CacheFilterPicker(filter: $filter).disabled(!hasCaches)
    }

    private var countText: some View {
        Text(count).foregroundStyle(.secondary).monospacedDigit()
    }
}

/// The caches table’s filter, in the Caches row next to the count.
struct CacheFilterPicker: View {
    @Binding var filter: CacheFilter

    var body: some View {
        Picker("Show", selection: $filter) {
            ForEach(CacheFilter.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel("Show Caches")
    }
}

/// A cache in the caches table, with its connection on All Connections:
/// cache IDs repeat across tenants.
struct ConnectionCacheRow: Identifiable {
    let row: CacheRow
    /// nil on one connection’s page.
    var connectionID: UUID? = nil
    var connectionName: String = ""

    var id: String { connectionID.map { "\($0.uuidString)|\(row.id)" } ?? "\(row.id)" }
    var healthRank: Int { row.healthRank }
    var name: String { row.name }
    var siteText: String { row.siteText }
    var contactSort: Date { row.contactSort }
    var usedSort: Int64 { row.usedSort }
    var pressureSort: Int { row.pressureSort }
    var servedSort: Int64 { row.servedSort }
    var savedSort: Int64 { row.savedSort }
    var topSort: String { row.topSort }
}
