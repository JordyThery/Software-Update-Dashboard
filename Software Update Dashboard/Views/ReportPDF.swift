import JTKit
import SwiftUI
import UniformTypeIdentifiers

/// Export Report as PDF: what the dashboard shows for one tracked Blueprint
/// or all of them, from their last refresh (nothing is read from Jamf), with
/// the devices that need attention and their diagnosis. Each section is
/// drawn on its own and placed on A4 pages, never cut in half.
@MainActor
enum ReportPDF {
    /// One Blueprint in the report: its last refresh and its history.
    struct Part {
        var tracked: TrackedBlueprint
        /// This session’s refresh, else one made from the newest saved refresh (`fromHistory`).
        var result: RefreshResult?
        var snapshots: [HistoryEntry]
        /// The result comes from the history: Blueprint health isn’t kept there.
        var fromHistory = false
        /// The content caches in each site of its devices; empty: none found.
        var sites: [SiteCaches] = []
        /// Its connection’s name, in a report of several connections.
        var connectionName: String?

        /// This session’s refresh, else the newest saved one, else none.
        init(tracked: TrackedBlueprint, result: RefreshResult?, saved: HistorySnapshot?, snapshots: [HistoryEntry]) {
            self.tracked = tracked
            self.snapshots = snapshots
            if let result {
                self.result = result
            } else if let saved {
                self.result = Self.result(saved, tracked: tracked)
                fromHistory = true
            }
        }

        /// What the dashboard shows, worked out again from a saved refresh’s devices.
        static func result(_ saved: HistorySnapshot, tracked: TrackedBlueprint) -> RefreshResult {
            RefreshResult(date: saved.date, tracked: tracked, blueprintName: tracked.blueprintName, blueprintChanged: nil,
                          blocks: [], settings: [], rule: saved.target ?? "", ruleKey: saved.ruleKey,
                          scope: saved.scope ?? [], unmatchedScope: 0, scopeChange: nil, members: [], devices: saved.devices,
                          majors: MajorRow.rows(saved.devices), zones: DeadlineZones.zones(devices: saved.devices, now: saved.date),
                          replacements: Replacement.list(saved.devices) { _ in nil }, coverage: nil, problems: [], health: nil)
        }
    }

    static let pageSize = CGSize(width: 595, height: 842)
    static let margin: CGFloat = 36
    static var contentWidth: CGFloat { pageSize.width - 2 * margin }
    /// Devices needing attention per block, so a long list breaks between rows.
    static let rowsPerBlock = 18
    /// Devices needing attention listed per Blueprint (ten blocks); the rest
    /// are counted, and every device is in the CSV export.
    static let maxAttentionRows = 180
    /// Gray text dark enough for paper (about 7.5:1 on white); the report is always light.
    static let secondaryInk = Color(white: 0.35)

    /// “Software Update Dashboard Report” (“ — Demo” in Demo Mode); with a
    /// connection’s name, or “All Connections”, after it.
    static func title(demo: Bool, connection: String? = nil) -> String {
        // a demo connection’s name already says Demo
        "Software Update Dashboard Report" + (connection.map { " — \($0)" } ?? "")
            + (demo && connection?.contains("(Demo)") != true ? " — Demo" : "")
    }

    /// One organization in a combined report: its name, its summary line and its Blueprints.
    struct Organization {
        var name: String
        var line: String
        var parts: [Part]
    }

    /// The combined report of several connections: a first page that says it
    /// covers several organizations and lists them, so it isn’t sent to one of
    /// them by mistake; then each connection from a new page, every Blueprint
    /// naming its connection.
    static func makeCombined(_ organizations: [Organization], demo: Bool, created: Date = Date()) async -> Data {
        let title = title(demo: demo, connection: "All Connections")
        var blocks: [(view: AnyView, newPage: Bool)] = []
        blocks.append((AnyView(ReportTitle(title: title, created: created, count: organizations.map(\.parts.count).reduce(0, +))), false))
        blocks.append((AnyView(ReportOrganizations(organizations: organizations.map { ($0.name, $0.line) })), false))
        // a connection without tracked Blueprints is only listed on the first page
        for organization in organizations where !organization.parts.isEmpty {
            blocks.append((AnyView(ReportConnectionHeader(name: organization.name, line: organization.line)), true))
            for (index, part) in organization.parts.enumerated() {
                var named = part
                named.connectionName = organization.name
                for (number, view) in sections(named).enumerated() {
                    blocks.append((view, number == 0 && index > 0))
                }
            }
        }
        return await render(blocks, title: title)
    }

    /// The PDF: a title, then each Blueprint from a new page. Drawn block by
    /// block on the main thread (the renderer needs it), giving way between
    /// blocks so the window stays responsive.
    static func make(_ parts: [Part], demo: Bool, created: Date = Date(), connection: String? = nil) async -> Data {
        let title = title(demo: demo, connection: connection)
        var blocks: [(view: AnyView, newPage: Bool)] = []
        blocks.append((AnyView(ReportTitle(title: title, created: created, count: parts.count)), false))
        for (index, part) in parts.enumerated() {
            for (number, view) in sections(part).enumerated() {
                blocks.append((view, number == 0 && index > 0))
            }
        }
        return await render(blocks, title: title)
    }

    /// One Blueprint’s blocks, in the dashboard’s order.
    static func sections(_ part: Part) -> [AnyView] {
        var views: [AnyView] = [AnyView(ReportBlueprintHeader(tracked: part.tracked, result: part.result, fromHistory: part.fromHistory,
                                                              connectionName: part.connectionName))]
        guard let result = part.result else { return views }
        // what the dashboard warns about (status reports not read, several steps, …), also on paper
        if !result.problems.isEmpty { views.append(AnyView(ReportProblems(problems: result.problems))) }
        views.append(AnyView(ProgressSection(counts: result.counts, pastDeadline: result.pastDeadline)))
        views.append(AnyView(CategoryGrid(counts: result.counts)))
        views.append(AnyView(ReadinessSection(devices: result.devices, showDevices: { _ in }, interactive: false)))
        if !part.sites.isEmpty { views.append(AnyView(SiteCachesSection(sites: part.sites))) }
        views.append(AnyView(MajorsSection(result: result)))
        if !part.fromHistory { views.append(AnyView(BlueprintHealthSection(result: result, versionsOnly: true))) }
        views.append(AnyView(HistoryChart(snapshots: part.snapshots, showsCounts: true)))
        views += deadlineBlocks(result)
        if !result.replacements.isEmpty { views.append(AnyView(ReplacementSection(result: result))) }
        let attention = attentionDevices(result)
        if attention.isEmpty {
            views.append(AnyView(ReportAttentionRows(title: "Devices to Check", devices: [])))
        } else {
            let listed = min(attention.count, maxAttentionRows)
            for start in stride(from: 0, to: listed, by: rowsPerBlock) {
                let end = min(start + rowsPerBlock, listed)
                let rows = Array(attention[start..<end])
                views.append(AnyView(ReportAttentionRows(title: start == 0 ? "Devices to Check" : "Devices to Check (continued)",
                                                         devices: rows, more: end == listed ? attention.count - listed : 0)))
            }
        }
        return views
    }

    /// Deadline rows per block: a row can take three lines, so a block always fits a page unscaled.
    static let deadlineRowsPerBlock = 12

    /// Deadline per Time Zone as a table with fixed columns, in blocks of
    /// `deadlineRowsPerBlock` rows, so a long one goes on over the next page
    /// instead of being squeezed onto one.
    static func deadlineBlocks(_ result: RefreshResult) -> [AnyView] {
        let rows = DeadlineRows.rows(result.zones, devices: result.devices)
        guard !rows.isEmpty else { return [AnyView(DeadlineZonesSection(result: result))] }
        let hasMacNote = result.zones.contains { $0.unusual == DeadlineZones.macNote }
        return stride(from: 0, to: rows.count, by: deadlineRowsPerBlock).map { start in
            let end = min(start + deadlineRowsPerBlock, rows.count)
            return AnyView(ReportDeadlineRows(title: start == 0 ? "Deadline per Time Zone" : "Deadline per Time Zone (continued)",
                                              rows: Array(rows[start..<end]), isLast: end == rows.count, macNote: hasMacNote,
                                              created: result.date))
        }
    }

    /// The devices whose diagnosis needs someone to look, not on target, by name.
    static func attentionDevices(_ result: RefreshResult) -> [DeviceStatus] {
        result.devices.filter { $0.category != .onTarget && $0.needsAttention }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Draws the blocks on pages: a block that doesn’t fit starts a new page;
    /// one taller than a page is scaled down to fit.
    static func render(_ blocks: [(view: AnyView, newPage: Bool)], title: String) async -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        let info = [kCGPDFContextTitle: title, kCGPDFContextCreator: "Software Update Dashboard"] as CFDictionary
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, info) else { return Data() }
        let available = pageSize.height - 2 * margin
        var used: CGFloat = 0
        var pageOpen = false
        func newPage() {
            if pageOpen { context.endPDFPage() }
            context.beginPDFPage(nil)
            pageOpen = true
            used = 0
        }
        for block in blocks {
            // a moment between blocks, so the window takes events and redraws
            try? await Task.sleep(for: .milliseconds(1))
            // its height at the page’s width: text that wraps makes it taller
            let renderer = ImageRenderer(content: block.view
                .frame(width: contentWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.colorScheme, .light)
                .padding(.bottom, 18))
            renderer.proposedSize = ProposedViewSize(width: contentWidth, height: nil)
            renderer.render { size, draw in
                let scale = size.height > available ? available / size.height : 1
                let height = size.height * scale
                if !pageOpen || block.newPage || used + height > available { newPage() }
                context.saveGState()
                context.translateBy(x: margin, y: pageSize.height - margin - used - height)
                context.scaleBy(x: scale, y: scale)
                draw(context)
                context.restoreGState()
                used += height
            }
        }
        if !pageOpen { newPage() }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}

/// The report’s first lines.
struct ReportTitle: View {
    let title: String
    let created: Date
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title.weight(.semibold))
            Text("Made \(created.formatted(date: .long, time: .shortened)) from the last refresh of \(Plural.count(count, "tracked Blueprint")); nothing was read from Jamf for it.")
                .font(.callout).foregroundStyle(ReportPDF.secondaryInk)
            Text("Times in this report are in the time zone of the Mac that made it (\(ThisMacZone.name(at: created))) unless it says otherwise.")
                .font(.callout).foregroundStyle(ReportPDF.secondaryInk)
        }
    }
}

/// Some rows of Deadline per Time Zone in the PDF: fixed column widths, so
/// words never wrap letter by letter, and a header on every block.
struct ReportDeadlineRows: View {
    let title: String
    let rows: [DeadlineRow]
    /// The last block: the notes under the table.
    var isLast = true
    var macNote = false
    /// The moment this Mac’s zone is named for (its offset changes with daylight saving time).
    var created = Date()

    static let zoneWidth: CGFloat = 180
    static let countWidth: CGFloat = 44
    static let deadlineWidth: CGFloat = 175

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            row("Time zone and target", "Devices", "Deadline", "Note", isHeader: true).font(.caption).foregroundStyle(ReportPDF.secondaryInk)
            ForEach(rows) { item in
                row(item.title, "\(item.deviceCount)", item.deadline, item.unusual ?? "")
            }
            if isLast {
                if macNote { Text(DeadlineZones.macNote + ".").font(.callout) }
                Text(ThisMacZone.deadlinesLine(at: created))
                    .font(.caption).foregroundStyle(ReportPDF.secondaryInk)
            }
        }
    }

    private func row(_ zone: String, _ count: String, _ deadline: String, _ note: String, isHeader: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(zone).frame(width: Self.zoneWidth, alignment: .leading)
            Text(count).monospacedDigit().frame(width: Self.countWidth, alignment: .trailing)
            Text(deadline).frame(width: Self.deadlineWidth, alignment: .leading)
            Text(note).font(isHeader ? .caption : .callout).frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A combined report’s first page: it covers several organizations, which.
struct ReportOrganizations: View {
    let organizations: [(name: String, line: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This report covers \(organizations.count) organizations")
                .font(.title3.weight(.semibold))
            Text("Send each organization only its own report (Export Report as PDF, one PDF per connection), not this one.")
                .font(.callout).foregroundStyle(ReportPDF.secondaryInk)
            ForEach(Array(organizations.enumerated()), id: \.offset) { _, organization in
                VStack(alignment: .leading, spacing: 2) {
                    Text(organization.name).font(.headline)
                    Text(organization.line).font(.callout).foregroundStyle(ReportPDF.secondaryInk)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(ReportPDF.secondaryInk, lineWidth: 1))
    }
}

/// Where a connection starts in a combined report.
struct ReportConnectionHeader: View {
    let name: String
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.title.weight(.semibold))
            Text(line).font(.callout).foregroundStyle(ReportPDF.secondaryInk)
        }
    }
}

/// A Blueprint’s name, rule, scope and the refresh the report comes from.
struct ReportBlueprintHeader: View {
    let tracked: TrackedBlueprint
    let result: RefreshResult?
    var fromHistory = false
    /// In a report of several connections: whose Blueprint it is.
    var connectionName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let connectionName {
                Text(connectionName).font(.callout.weight(.semibold)).foregroundStyle(ReportPDF.secondaryInk)
            }
            Text(tracked.blueprintName).font(.title2.weight(.semibold))
            if let result {
                Text(result.rule)
                Text("Refresh of \(result.date.formatted(date: .long, time: .shortened))"
                     + (fromHistory ? ", the newest saved one (Blueprint health isn’t kept in the history)" : ""))
                    .foregroundStyle(ReportPDF.secondaryInk)
                Text("Scope: \(result.scope.isEmpty ? "no Jamf Pro groups" : result.scope.map(\.name).joined(separator: ", ")); "
                     + "\(Plural.count(result.devices.count, "device")), each counted once")
                    .font(.callout).foregroundStyle(ReportPDF.secondaryInk)
            } else {
                Text("Never refreshed: refresh it to include it in the report.")
                    .foregroundStyle(ReportPDF.secondaryInk)
            }
        }
    }
}

/// The refresh’s warnings, as the dashboard shows them.
struct ReportProblems: View {
    let problems: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(problems, id: \.self) { WarningLabel($0).font(.callout) }
        }
    }
}

/// Some of the devices needing attention, with their diagnosis.
struct ReportAttentionRows: View {
    let title: String
    let devices: [DeviceStatus]
    /// Devices needing attention past the report’s limit (`maxAttentionRows`), after the last rows.
    var more = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            if devices.isEmpty {
                Text("No device to check.").foregroundStyle(ReportPDF.secondaryInk)
            } else {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 4) {
                    GridRow {
                        Text("Device"); Text("Serial"); Text("OS"); Text("Target"); Text("Diagnosis")
                    }
                    .font(.caption.weight(.semibold))
                    ForEach(devices) { device in
                        GridRow {
                            Text(device.name).lineLimit(2)
                            Text(device.serial).monospaced()
                            Text(device.currentOS)
                            Text(device.targetVersion ?? "–")
                            Text(device.diagnosis).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.subheadline)
                    }
                }
                if more > 0 {
                    Text("And \(Plural.count(more, "more device")) to check; every device is in the device list CSV (Export › Device List as CSV).")
                        .font(.callout).foregroundStyle(ReportPDF.secondaryInk)
                }
            }
        }
    }
}

/// The PDF for the Save panel.
struct PDFReportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
