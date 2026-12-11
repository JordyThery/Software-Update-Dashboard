import JTKit
import SwiftUI

/// Find a Device: a serial number or name in every tracked Blueprint, from
/// each one’s last refresh; opening a match shows it in its Blueprint.
struct FindDeviceSheet: View {
    let model: DashboardModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var selected: DeviceSearch.Match.ID?
    /// The field, or the list of matches (Down Arrow moves there).
    private enum Focus { case field, list }
    @FocusState private var focus: Focus?
    /// “Search All Connections”: the other connections’ Blueprints, from their newest saved refresh.
    @State private var others: [DeviceSearch.Source]?
    @State private var isSearchingOthers = false

    private var matches: [DeviceSearch.Match] { DeviceSearch.matches(text, in: model.searchSources() + (others ?? [])) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Find a Device").font(.headline)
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
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Searches the last refresh of every tracked Blueprint; nothing is read from Jamf.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else if matches.isEmpty {
                ContentUnavailableView.search(text: text)
                if isSearchingOthers {
                    HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                } else if others == nil && model.canSearchOtherConnections {
                    HStack {
                        Spacer()
                        Button("Search All Connections") { searchOthers() }
                            .help("Also search the other connections’ tracked Blueprints, from their last saved refresh")
                        Spacer()
                    }
                } else if let others {
                    Text("Also searched the last saved refresh of \(Plural.count(Set(others.map(\.tracked.connectionID)).count, "other connection")).")
                        .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity)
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
        .frame(width: 480, height: 420)
        .onAppear { focus = .field }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Show Device") {
                    if let match = chosen { open(match) }
                }
                .disabled(chosen == nil)
            }
        }
    }

    /// The selected match, else the first.
    /// Search All Connections: says when it’s done, also to VoiceOver.
    private func searchOthers() {
        isSearchingOthers = true
        Task {
            others = await model.otherConnectionsSources()
            isSearchingOthers = false
            AccessibilityNotification.Announcement(matches.isEmpty ? "No matches in the other connections"
                                                   : "\(Plural.count(matches.count, "match", "matches"))").post()
        }
    }

    private var chosen: DeviceSearch.Match? { matches.first { $0.id == selected } ?? matches.first }

    private func open(_ match: DeviceSearch.Match) {
        model.show(match)
        dismiss()
    }
}
