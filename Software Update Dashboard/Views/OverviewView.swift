import JTKit
import SwiftUI

/// Every tracked Blueprint at a glance: how far along it is, and when it
/// was last read.
struct OverviewView: View {
    let model: DashboardModel
    let automation: AutoRefresh
    @Binding var sheet: BlueprintSheet?
    /// Export Report as PDF for one connection (its section’s menu).
    var exportConnection: (UUID) -> Void = { _ in }

    var body: some View {
        Group {
            if model.trackedBlueprints.isEmpty {
                ContentUnavailableView {
                    Label("No Tracked Blueprints", systemImage: "square.stack.3d.up")
                } description: {
                    Text("Track a Blueprint with a software update. Its scope says which devices count.")
                } actions: {
                    Button("Track a Blueprint…") { sheet = .track }
                        .disabled(model.connections.demoChoice.isActive)
                        .help(model.connections.demoChoice.isActive ? "Demo Mode has its own sample Blueprints." : "Track a Blueprint with a software update")
                }
            } else if model.showsSeveralConnections {
                // All Connections: a section per connection, in the order of the saved connections
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        Text(model.acrossConnections)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        ForEach(model.connectionIDsInView, id: \.self) { id in
                            ConnectionSection(model: model, connectionID: id, exportReport: { exportConnection(id) })
                        }
                    }
                    // the dashboard’s readable width: each section’s buttons stay by its cards
                    .frame(maxWidth: 1000, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                }
            } else {
                ScrollView {
                    BlueprintCards(model: model, tracked: model.trackedBlueprints)
                        .padding(20)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // also while a run goes on after automatic refresh was turned off, so Stop stays at hand
            if (automation.isOn || automation.isRunning) && !model.trackedBlueprints.isEmpty { AutomationLine(automation: automation) }
        }
        .navigationTitle("Overview")
        .toolbar {
            ToolbarItem {
                // the same place either way: Refresh All, or Stop Refresh while the first reads or Refresh All run
                if model.isReadingAll {
                    Button {
                        model.stopReadingAll()
                    } label: {
                        Label("Stop Refresh", systemImage: "stop.fill")
                    }
                    .help("Stop reading the tracked Blueprints from Jamf; what was read so far stays")
                } else {
                    Button {
                        model.startRefreshAll()
                    } label: {
                        Label("Refresh All", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.trackedBlueprints.isEmpty || !model.refreshing.isEmpty)
                    .help("Read every tracked Blueprint from Jamf again")
                }
            }
        }
        // the first look at a connection reads its Blueprints once; the model
        // runs it (and again after a switch of connection), so leaving the
        // Overview never stops it (Stop Refresh does)
        .onAppear { model.readFirstTime() }
    }
}

/// Tracked Blueprints as cards.
struct BlueprintCards: View {
    let model: DashboardModel
    let tracked: [TrackedBlueprint]

    var body: some View {
        // cards of a row start at the top and are as tall as the tallest of the row
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
            ForEach(tracked) { tracked in
                BlueprintCard(model: model, tracked: tracked)
            }
        }
    }
}

/// One connection with “All Connections”: its name, what its Blueprints
/// add up to, and their cards.
struct ConnectionSection: View {
    let model: DashboardModel
    let connectionID: UUID
    /// Export this connection’s report as PDF, to send to that organization.
    var exportReport: () -> Void = {}

    var body: some View {
        let summary = model.summary(of: connectionID)
        let tracked = model.trackedBlueprints(of: connectionID)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Label(model.connectionName(connectionID), systemImage: "building.2")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    readControls
                }
                HStack(spacing: 0) {
                    Text(summary.line)
                    if let date = summary.oldestRead {
                        Text(" · Read \(date.formatted(.relative(presentation: .named)))")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
                if let other = model.sameJamfPro(as: connectionID) {
                    Text("Same Jamf Pro as \(other)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                // the connection itself couldn’t be read: its last results stay, with their dates
                if let line = model.connectionFailureLine(connectionID) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        // every line of it: the hint where to fix it comes last
                        WarningLabel(line).font(.callout).fixedSize(horizontal: false, vertical: true)
                        Button("Try Again") { model.retry(connection: connectionID) }
                    }
                }
            }
            if !tracked.isEmpty {
                BlueprintCards(model: model, tracked: tracked)
            }
        }
    }

    private var name: String { model.connectionName(connectionID) }

    /// While its Blueprints are read: how far, and Stop for this connection
    /// only; otherwise Refresh for this connection.
    @ViewBuilder private var readControls: some View {
        if let progress = model.connectionProgress[connectionID] {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading \(min(progress.done + 1, progress.total)) of \(Plural.count(progress.total, "Blueprint"))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Stop") { model.stopRefresh(connection: connectionID) }
                    .help("Stop reading this connection; the others carry on and what was read stays")
                    // VoiceOver and Voice Control: which connection, as every section has one
                    .accessibilityLabel("Stop Reading \(name)")
                    .accessibilityInputLabels(["Stop", "Stop Reading \(name)"])
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Reading \(name)")
        } else if !model.trackedBlueprints(of: connectionID).isEmpty {
            HStack(spacing: 8) {
                Button("Refresh") { model.startRefresh(connection: connectionID) }
                    .help("Read this connection’s tracked Blueprints from Jamf again")
                    .accessibilityLabel("Refresh \(name)")
                    .accessibilityInputLabels(["Refresh", "Refresh \(name)"])
                Button("Export Report as PDF…", action: exportReport)
                    .help("Save this connection’s report as PDF, to send to that organization")
                    .accessibilityLabel("Export Report of \(name) as PDF")
                    .accessibilityInputLabels(["Export Report", "Export Report of \(name)"])
            }
        }
    }
}

/// One tracked Blueprint in the overview.
struct BlueprintCard: View {
    let model: DashboardModel
    let tracked: TrackedBlueprint

    var body: some View {
        let latest = model.latestCounts(tracked.id)
        Button {
            model.selection = .blueprint(tracked.id)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Label(tracked.blueprintName, systemImage: "square.stack.3d.up")
                        .font(.headline)
                    Spacer()
                    if model.refreshing.contains(tracked.id) { ProgressView().controlSize(.small) }
                }
                if let rule = latest?.rule ?? model.results[tracked.id]?.rule {
                    Text(rule).font(.subheadline).foregroundStyle(.secondary)
                }
                if let latest {
                    HStack(alignment: .center, spacing: 14) {
                        Gauge(value: (latest.counts.percentOnTarget ?? 0) / 100) {
                            EmptyView()
                        } currentValueLabel: {
                            Text(latest.counts.percentText)
                        }
                        .gaugeStyle(.accessoryCircularCapacity)
                        .tint(.green)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(latest.counts[.onTarget]) of \(latest.counts.updatable) updatable on target")
                            // of the same refresh as the counts beside it
                            if let pastDeadline = latest.pastDeadline, pastDeadline > 0 {
                                Text("\(pastDeadline) past the deadline").foregroundStyle(.secondary)
                            }
                            // “Read now”, “Read 2 hours ago”: when Jamf was last read
                            Text("Read \(latest.date.formatted(.relative(presentation: .named)))")
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                    ProgressBar(counts: latest.counts)
                    // the bar’s other groups in words, not by colour alone
                    if let line = latest.counts.barGroupsLine {
                        Text(line).font(.caption).foregroundStyle(.secondary)
                    }
                    if model.errors[tracked.id] != nil {
                        WarningLabel("The last refresh stopped; showing an earlier one").font(.callout)
                    } else if let line = model.incompleteLine(tracked.id) {
                        WarningLabel(line).font(.callout)
                    }
                } else if let error = model.errors[tracked.id] {
                    if error == DashboardModel.stopped {
                        Text("Refresh stopped; not read yet").foregroundStyle(.secondary)
                    } else {
                        WarningLabel(error).font(.callout).lineLimit(3)
                    }
                } else {
                    Text("Not read yet").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(.background.secondary, in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the Blueprint’s dashboard")
    }
}

/// The five progress groups as one bar.
struct ProgressBar: View {
    let counts: CategoryCounts

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 1) {
                ForEach(ProgressGroup.allCases) { group in
                    let count = group.count(in: counts)
                    if count > 0 {
                        Rectangle()
                            .fill(group.color)
                            .frame(width: max(2, geometry.size.width * CGFloat(count) / CGFloat(max(1, counts.total))))
                            .help("\(group.rawValue): \(count)")
                    }
                }
            }
        }
        .frame(height: 8)
        .clipShape(.capsule)
        .accessibilityElement()
        .accessibilityLabel(ProgressGroup.allCases.map { "\($0.rawValue) \($0.count(in: counts))" }.joined(separator: ", "))
    }
}
