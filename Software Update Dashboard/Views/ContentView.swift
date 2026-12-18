import JTKit
import UniformTypeIdentifiers
import SwiftUI

/// The main window: the overview and the tracked Blueprints in the sidebar,
/// the selected one in the detail, and the connection in use in the toolbar.
struct ContentView: View {
    let connections: ConnectionsModel
    let model: DashboardModel
    let automation: AutoRefresh
    @State private var sheet: BlueprintSheet?
    @State private var page: BlueprintView.Page = .dashboard
    /// Set by the menu or the toolbar: true for the CSV, false for the summary.
    @State private var exportRequest: Bool?
    /// Export Report as PDF, ready for the Save panel, and its file name.
    @State private var pdfReport: PDFReportDocument?
    @State private var pdfName = ""
    /// The PDF report is being drawn: said at the top of the window.
    @State private var isMakingPDF = false
    /// The tracked Blueprint whose Stop Tracking waits for confirmation.
    @State private var stopTracking: UUID?
    /// With All Connections, Export Report of All Blueprints asks: one PDF per connection, or one combined.
    @State private var choosesReports = false
    /// Writing the reports per connection failed.
    @State private var reportProblem: (title: String, text: String)?

    init(connections: ConnectionsModel, model: DashboardModel, automation: AutoRefresh) {
        self.connections = connections
        self.model = model
        self.automation = automation
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model, sheet: $sheet, stopTracking: $stopTracking)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            Group {
                if connections.connectionInUse == nil {
                    NoConnectionView(demo: connections.demo)
                } else if model.selection == .caches {
                    if model.showsSeveralConnections {
                        AllConnectionsCachesView(model: model)
                    } else {
                        CachesView(model: model)
                    }
                } else if case .blueprint(let id)? = model.selection, let tracked = model.tracked(id) {
                    BlueprintView(model: model, tracked: tracked, page: $page, exportRequest: $exportRequest, sheet: $sheet,
                                  exportPDF: exportPDF)
                } else {
                    OverviewView(model: model, automation: automation, sheet: $sheet,
                                 exportConnection: { id in makeReport(name: model.reportName(connection: id)) { await model.reportPDF(connection: id) } })
                }
            }
            .safeAreaInset(edge: .top) {
                if let copy = model.shownUnreadableCopy {
                    UnreadableListBanner(model: model, copy: copy)
                }
                if isMakingPDF {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Making the PDF report…").font(.callout)
                        Spacer()
                    }
                    .padding(.horizontal, 20).padding(.vertical, 6)
                    .background(.bar)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                ConnectionPicker(store: connections.saved, role: connections.role())
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    sheet = .findDevice
                } label: {
                    Label("Find a Device", systemImage: "location.magnifyingglass")
                }
                .help("Find a device by serial number or name in every tracked Blueprint (⇧⌘F)")
                .disabled(model.trackedBlueprints.isEmpty)
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .track: AddBlueprintSheet(model: model)
            case .compare(let id): CompareGroupSheet(model: model, trackedID: id)
            case .updateStarted(let id): UpdateStartedSheet(model: model, trackedID: id)
            case .notifications(let id): NotificationSheet(model: model, trackedID: id)
            case .findDevice: FindDeviceSheet(model: model)
            }
        }
        .confirmationDialog(stopTrackingTitle, isPresented: Binding(get: { stopTracking != nil }, set: { if !$0 { stopTracking = nil } }),
                            titleVisibility: .visible) {
            Button("Stop Tracking and Delete History", role: .destructive) {
                if let id = stopTracking { model.remove(id) }
                stopTracking = nil
            }
            Button("Cancel", role: .cancel) { stopTracking = nil }
        } message: {
            Text(stopTrackingMessage)
        }
        .confirmationDialog("Open \(Plural.count(model.pagesToConfirm?.count ?? 0, "Device")) in Jamf Pro?",
                            isPresented: Binding(get: { model.pagesToConfirm != nil }, set: { if !$0 { model.pagesToConfirm = nil } }),
                            titleVisibility: .visible) {
            Button("Open \(model.pagesToConfirm?.count ?? 0) Pages") { model.open(model.pagesToConfirm ?? [], confirmed: true) }
            Button("Cancel", role: .cancel) { model.pagesToConfirm = nil }
        } message: {
            Text("Each device opens in its own browser tab.")
        }
        .confirmationDialog("Export Reports of All Connections", isPresented: $choosesReports, titleVisibility: .visible) {
            Button("One PDF per Connection…") { exportPerConnection() }
                .keyboardShortcut(.defaultAction)
            Button("One Combined PDF…") {
                // only while several connections are still in view: never a “combined” report of one
                guard model.showsSeveralConnections else { return }
                makeReport(name: model.combinedReportName()) { await model.combinedReportPDF() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Send each organization only its own report. The combined PDF covers every organization and says so on its first page.")
        }
        .alert(reportProblem?.title ?? "", isPresented: Binding(get: { reportProblem != nil }, set: { if !$0 { reportProblem = nil } })) {
            Button("OK") { reportProblem = nil }
        } message: {
            Text(reportProblem?.text ?? "")
        }
        .alert("Demo Mode Opens Nothing", isPresented: Binding(get: { model.demoPages != nil }, set: { if !$0 { model.demoPages = nil } })) {
            Button("OK") { model.demoPages = nil }
        } message: {
            Text(Self.demoPagesText(model.demoPages ?? []))
        }
        // Find a Device opens a device: its Blueprint’s device list
        .onChange(of: model.deviceToShow) {
            if model.deviceToShow != nil { page = .devices }
        }
        .focusedSceneValue(\.blueprintFocus, BlueprintFocus(
            model: model, page: selectedID != nil ? $page : nil, sheet: $sheet,
            export: selectedID != nil ? { exportRequest = $0 } : nil, exportPDF: exportPDF, stopTracking: $stopTracking))
        .fileExporter(isPresented: Binding(get: { pdfReport != nil }, set: { if !$0 { pdfReport = nil } }),
                      document: pdfReport, contentType: .pdf, defaultFilename: pdfName) { result in
            pdfReport = nil
            // a save that failed says so; Cancel in the Save panel isn’t a failure
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
                reportProblem = ("The Report Couldn’t Be Saved", error.localizedDescription)
            }
        }
    }

    /// What Demo Mode says instead of opening pages: the first few, and how many more.
    static func demoPagesText(_ urls: [URL]) -> String {
        let shown = urls.prefix(3).map(\.absoluteString)
        let more = urls.count > shown.count ? "\nand \(urls.count - shown.count) more" : ""
        return "With a real connection, this opens in your browser:\n" + shown.joined(separator: "\n") + more
    }

    /// Makes the report (all tracked Blueprints, or the one on screen) and
    /// opens the Save panel. With All Connections, all tracked Blueprints
    /// ask first: one PDF per connection, or one combined PDF.
    private func exportPDF(all: Bool) {
        guard !isMakingPDF else { return }
        if all && model.showsSeveralConnections {
            choosesReports = true
            return
        }
        let id = all ? nil : selectedID
        // named now, for the Blueprint chosen, whatever happens while it is drawn
        makeReport(name: model.reportName(id)) { await model.reportPDF(id.map { [$0] }) }
    }

    /// Draws a report, then opens the Save panel with its name.
    private func makeReport(name: String, _ make: @escaping () async -> Data) {
        guard !isMakingPDF else { return }
        isMakingPDF = true
        Task {
            let data = await make()
            isMakingPDF = false
            pdfName = name
            pdfReport = PDFReportDocument(data: data)
        }
    }

    /// One PDF per connection: a folder is chosen, then each connection’s
    /// report is written into it under its own name.
    private func exportPerConnection() {
        guard !isMakingPDF else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        panel.message = "Choose a folder for one report per connection."
        // attached to the window, as a sheet, so only this window waits
        let chosen: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let folder = panel.url else { return }
            writeReports(to: folder)
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: chosen) } else { chosen(panel.runModal()) }
    }

    private func writeReports(to folder: URL) {
        isMakingPDF = true
        Task {
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            let reports = await model.writeConnectionReports(to: folder)
            // what was written is shown, also when another connection’s report failed
            if !reports.written.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(reports.written) }
            if let title = reports.problemTitle { reportProblem = (title, reports.problemText) }
            isMakingPDF = false
        }
    }

    private var stopTrackingTitle: String {
        "Stop tracking “\(stopTracking.flatMap { model.tracked($0)?.blueprintName } ?? "this Blueprint")”?"
    }

    private var stopTrackingMessage: String {
        let refreshes = stopTracking.map { model.snapshots($0).count } ?? 0
        let history = refreshes == 0 ? "Its history on this Mac will be deleted."
            : "Its history on this Mac (\(refreshes) \(refreshes == 1 ? "refresh" : "refreshes")) will be deleted and can’t be restored."
        return history + " Nothing changes in Jamf."
    }

    private var selectedID: UUID? {
        if case .blueprint(let id)? = model.selection { return id }
        return nil
    }
}

/// The sheets of the main window.
enum BlueprintSheet: Identifiable, Hashable {
    case track
    case compare(UUID)
    case updateStarted(UUID)
    case notifications(UUID)
    case findDevice

    var id: String {
        switch self {
        case .track: "track"
        case .compare(let id): "compare \(id)"
        case .updateStarted(let id): "started \(id)"
        case .notifications(let id): "notifications \(id)"
        case .findDevice: "find device"
        }
    }
}

/// The overview and the tracked Blueprints.
struct SidebarView: View {
    @Bindable var model: DashboardModel
    @Binding var sheet: BlueprintSheet?
    @Binding var stopTracking: UUID?

    var body: some View {
        List(selection: $model.selection) {
            Label("Overview", systemImage: "square.grid.2x2")
                .tag(DashboardModel.Selection.overview)
            // always there: the empty state says when the caches were last read
            Label("Content Caches", systemImage: "server.rack")
                .badge(model.cacheCount)
                .tag(DashboardModel.Selection.caches)
            if model.showsSeveralConnections {
                // All Connections: under each connection’s name, so Blueprints of the same name stay apart
                ForEach(model.connectionIDsInView, id: \.self) { id in
                    let tracked = model.trackedBlueprints(of: id)
                    if !tracked.isEmpty {
                        Section(model.connectionName(id)) { rows(tracked) }
                    }
                }
            } else {
                Section("Tracked Blueprints") { rows(model.trackedBlueprints) }
            }
        }
        .toolbar {
            ToolbarItem {
                Button {
                    sheet = .track
                } label: {
                    Label("Track a Blueprint…", systemImage: "plus")
                }
                .disabled(model.connectionIDsInView.isEmpty || model.connections.demoChoice.isActive || !model.canChangeTracked)
                .help(model.connections.demoChoice.isActive ? "Demo Mode has its own sample Blueprints." : "Track a Blueprint with a software update")
            }
        }
    }

    private func rows(_ list: [TrackedBlueprint]) -> some View {
                ForEach(list) { tracked in
                    Label(tracked.blueprintName, systemImage: "square.stack.3d.up")
                        .badge(model.latestCounts(tracked.id).map { latest in
                            // the last refresh wasn’t complete: the share is the last complete one’s; a symbol and its help say so
                            model.isIncomplete(tracked.id)
                                ? Text("\(Image(systemName: "exclamationmark.triangle.fill")) \(latest.counts.percentText)")
                                : Text(latest.counts.percentText)
                        })
                        .help(model.incompleteLine(tracked.id) ?? "")
                        .tag(DashboardModel.Selection.blueprint(tracked.id))
                        .contextMenu {
                            Button("Refresh") { Task { await model.refreshAnnouncing(tracked.id) } }
                            Button("Compare with a Group…") { sheet = .compare(tracked.id) }
                            Button("Set Update Start…") { sheet = .updateStarted(tracked.id) }
                            Button("Notifications…") { sheet = .notifications(tracked.id) }
                            Divider()
                            Button("Open in Jamf Pro") { model.page(of: tracked.id).map { model.open([$0]) } }
                                .disabled(model.page(of: tracked.id) == nil)
                            Divider()
                            Button("Stop Tracking…", role: .destructive) { stopTracking = tracked.id }
                                .disabled(!model.canChangeTracked)
                        }
                }
    }
}

/// The saved tracked Blueprints couldn’t be read: they were copied, and
/// nothing is saved over them.
struct UnreadableListBanner: View {
    let model: DashboardModel
    let copy: String
    @State private var confirmsNewList = false
    @State private var exportError: String?

    var body: some View {
        WarningBanner(text: "The saved list of tracked Blueprints couldn’t be read. A copy was kept, and changes to the list aren’t saved until you start a new list.",
                      detail: exportError, help: "The copy is the setting “\(copy)”.") {
            Button("Show Copy in Finder") {
                do {
                    NSWorkspace.shared.activateFileViewerSelecting([try model.exportUnreadableCopy()])
                } catch {
                    exportError = error.localizedDescription
                }
            }
            Button("Start a New List…") { confirmsNewList = true }
        }
        .confirmationDialog("Start a new list of tracked Blueprints?", isPresented: $confirmsNewList, titleVisibility: .visible) {
            Button("Start a New List") { model.startNewTrackedList() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The copy of the list that couldn’t be read is kept; nothing is deleted. Histories on this Mac are kept.")
        }
    }
}

/// What the window shows before there is a connection to read.
struct NoConnectionView: View {
    let demo: DemoMode

    var body: some View {
        ContentUnavailableView {
            Label("No Connection", systemImage: "network.slash")
        } description: {
            Text("Add a Jamf Platform API connection in Settings, or try the app with sample devices in Demo Mode.")
        } actions: {
            SettingsLink { Text("Open Settings…") }
            DemoModeToggle(demo: demo)
        }
    }
}

#Preview {
    let connections = ConnectionsModel.preview()
    let model = DashboardModel(connections: connections)
    ContentView(connections: connections, model: model, automation: AutoRefresh(model: model, defaults: connections.defaults))
}
