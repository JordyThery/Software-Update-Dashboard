import JTKit
import SwiftUI

/// The Settings window’s Connections tab: JTKit’s shared list and editor for
/// the saved Jamf Platform API connections, with the Jamf Pro server’s time
/// zone and what the connection needs below the fields.
struct SettingsView: View {
    let connections: ConnectionsModel
    /// The dashboard: what a deleted connection left on this Mac, and deleting it.
    var model: DashboardModel?
    /// Ends the “Server Time Zone Set Wrong” Demo Situation (its Use UTC).
    var endDemoServerTimeZone: () -> Void = {}
    /// The question after a connection was deleted: also delete its data on this Mac?
    @State private var question: DashboardModel.LeftoverData?
    /// Data of connections removed earlier, offered below the list.
    @State private var leftover: DashboardModel.LeftoverData?

    var body: some View {
        // a modifier, not a stack around it: the shared tab names itself (its tabItem)
        tab.safeAreaInset(edge: .bottom, spacing: 0) {
            if question == nil, let leftover {
                VStack(spacing: 0) {
                    Divider()
                    HStack(spacing: 12) {
                        Label("Data left by deleted connections is still on this Mac: \(leftover.what).", systemImage: "externaldrive")
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Delete…") { question = leftover }
                            .help("Delete the tracked Blueprints, history and content caches of connections that were deleted")
                    }
                    .padding(10)
                }
                .background(.background)
            }
        }
        .task(id: connections.lastDeleted) {
            guard let model else { return }
            if let deleted = connections.lastDeleted {
                connections.lastDeleted = nil
                question = model.leftover(ofDeleted: deleted.id, name: deleted.name)
            }
            leftover = model.leftoverOfRemovedConnections()
        }
        .alert(question?.title ?? "", isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
               presenting: question) { data in
            Button("Delete", role: .destructive) {
                Task {
                    await model?.deleteLeftover(data)
                    leftover = model?.leftoverOfRemovedConnections()
                }
            }
            // Keep is the default (Return): deleting can't be undone
            Button("Keep", role: .cancel) { leftover = model?.leftoverOfRemovedConnections() }
                .keyboardShortcut(.defaultAction)
        } message: { data in
            Text(data.message)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // Demo Mode’s connection isn’t in the list below: while its Demo Situation sets a
            // server time zone, it is shown here, as a saved connection’s would be
            if connections.demoChoice.isActive, let zone = connections.demoServerTimeZone {
                VStack(spacing: 0) {
                    demoServerTimeZone(zone)
                    Divider()
                }
                .background(.background)
            }
        }
    }

    private func demoServerTimeZone(_ zone: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Demo connection’s Jamf Pro server time zone", value: zone)
            if connections.serverTimeZoneLooksWrong {
                WarningLabel(ServerTimeZoneCheck.warning(zone: zone))
                Button("Use UTC") { endDemoServerTimeZone() }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tab: some View {
        ConnectionsSettingsTab(
            store: connections.saved,
            services: [.jamfPlatform],
            optionalFields: [.jamfProWebURL],
            roles: [connections.role()],
            newRecord: ConnectionsModel.newRecord,
            didDelete: { connections.connectionWasDeleted($0) },
            test: { record, typed in try await connections.testConnection(record, typed: typed) }
        ) { record in
            Section {
                Picker("Jamf Pro server time zone", selection: record.serverTimeZone) {
                    ForEach(Self.timeZones, id: \.self) { Text($0).tag($0) }
                }
                Text("Jamf Pro writes the times of devices’ status reports in its own time zone. Jamf Cloud servers normally use UTC.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                // a refresh found the status times one setting’s offset away from the last contacts
                if let warning = connections.serverTimeZoneWarning(forID: record.wrappedValue.id) {
                    WarningLabel(warning)
                    Button("Use UTC") { record.wrappedValue.serverTimeZone = AppConnection.defaultServerTimeZone }
                }
            }
            Section {
                Text(Self.help)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// UTC first, then every zone the Mac knows.
    static let timeZones = [AppConnection.defaultServerTimeZone]
        + TimeZone.knownTimeZoneIdentifiers.filter { $0 != AppConnection.defaultServerTimeZone }.sorted()

    static let help = """
        Create an integration in Jamf Account scoped to a platform environment, in the region your Jamf Pro is hosted in. \
        It needs these read permissions only: \(ConnectionsModel.permissions.joined(separator: ", ")). \
        Software Update Dashboard never changes anything in Jamf. Copy the environment ID from the integration’s details. \
        Integrations expire after six months. \
        The client secret is stored in the Keychain. \
        The Jamf Pro web address is optional: it is only used to open devices and Blueprints in Jamf Pro in your browser.
        """
}

#Preview {
    SettingsTabs {
        // Never the saved connections: a throwaway list.
        SettingsView(connections: .preview())
    }
}
