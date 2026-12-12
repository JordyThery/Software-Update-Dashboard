import JTKit
import SwiftUI

/// Find a Device: a serial number or name in every tracked Blueprint of its
/// scope, from each one’s last refresh; opening a match shows it in its
/// Blueprint.
struct FindDeviceSheet: View {
    let model: DashboardModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var selected: DeviceSearch.Match.ID?
    /// The field, or the list of matches (Down Arrow moves there).
    private enum Focus { case field, list }
    @FocusState private var focus: Focus?
    /// This Connection or All Connections; starts as what the window shows.
    @State private var scope: DeviceSearch.Scope
    /// With All Connections: the other connections’ Blueprints, from their newest saved refresh.
    @State private var others: [DeviceSearch.Source]?
    @State private var isSearchingOthers = false

    init(model: DashboardModel) {
        self.model = model
        _scope = State(initialValue: model.findScopeStart)
    }

    private var matches: [DeviceSearch.Match] {
        let sources = model.searchSources(scope) + (scope == .allConnections ? others ?? [] : [])
        return DeviceSearch.matches(text, in: sources)
    }

    var body: some View {
        SheetFrame(title: "Find a Device", systemImage: "location.magnifyingglass", isBusy: isSearchingOthers) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Serial number or name", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .field)
                    .onSubmit { if let match = chosen { open(match) } }
                    // Return and Show Device open the same, highlighted match
                    .onChange(of: text) { selected = matches.first?.id }
                    .onKeyPress(.downArrow) {
                        // into the matches, on the highlighted one
                        guard !matches.isEmpty else { return .ignored }
                        if selected == nil { selected = matches.first?.id }
                        focus = .list
                        return .handled
                    }
                if model.offersFindScope {
                    Picker("Search In", selection: $scope) {
                        ForEach(DeviceSearch.Scope.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel("Search In")
                }
                Text(model.findHint(scope))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if text.trimmingCharacters(in: .whitespaces).isEmpty {
                    Spacer(minLength: 0)
                } else if matches.isEmpty {
                    if isSearchingOthers {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView.search(text: text)
                        // nothing in this connection: the wider scope is one click away
                        if scope == .thisConnection && model.offersFindScope {
                            Button("Search All Connections") { scope = .allConnections }
                                .help("Also search the other connections’ tracked Blueprints, from their last saved refresh")
                                .frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    List(matches, selection: $selected) { match in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(match.device.name.isEmpty ? match.device.serial : match.device.name)
                                Text(([match.device.serial] + [match.connectionName].compactMap { $0 } + [match.blueprintName]).joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            StatusBadge(match.device.category.title, style: match.device.category.badgeStyle)
                        }
                        .tag(match.id)
                        .accessibilityElement(children: .combine)
                    }
                    .focused($focus, equals: .list)
                    .contextMenu(forSelectionType: DeviceSearch.Match.ID.self) { _ in } primaryAction: { ids in
                        if let match = matches.first(where: { ids.contains($0.id) }) { open(match) }
                    }
                    if let date = matches.compactMap(\.date).min() {
                        Text("From refreshes of \(date.formatted(date: .abbreviated, time: .shortened)) and later.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
        } footer: {
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Show Device") {
                if let match = chosen { open(match) }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(chosen == nil)
        }
        .frame(width: 480, height: 480)
        .onAppear { focus = .field }
        // another scope, or the other connections read: the first match highlighted again
        .onChange(of: scope) { selected = matches.first?.id }
        .onChange(of: others?.count) { selected = matches.first?.id }
        // All Connections: the other connections’ saved refreshes, read once
        .task(id: scope) { await searchOthersIfNeeded() }
    }

    /// All Connections: the connections the window doesn’t show, from their
    /// newest saved refresh; says when it’s done, also to VoiceOver.
    private func searchOthersIfNeeded() async {
        guard scope == .allConnections, others == nil, model.canSearchOtherConnections else { return }
        isSearchingOthers = true
        others = await model.otherConnectionsSources()
        isSearchingOthers = false
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        AccessibilityNotification.Announcement(matches.isEmpty ? "No matches in any connection"
                                               : "\(Plural.count(matches.count, "match", "matches"))").post()
    }

    /// The selected match, else the first.
    private var chosen: DeviceSearch.Match? { matches.first { $0.id == selected } ?? matches.first }

    private func open(_ match: DeviceSearch.Match) {
        model.show(match)
        dismiss()
    }
}
