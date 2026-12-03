import Foundation
import Testing
import JTKit
@testable import Software_Update_Dashboard

/// The README’s Permissions table against the permissions the code asks
/// for: the required rows are the ones Test Connection checks
/// (`ConnectionsModel.requiredChecks`), the optional rows the ones it
/// can do without (`ConnectionsModel.optionalPermissions`). Both ways: a
/// permission the code needs is in the table, and a row is one the code needs.
struct ReadmePermissionsTests {
    struct Row: Equatable {
        var permission: String
        var scope: String
        var isRequired: Bool
    }

    /// The README at the repository root, found from this file.
    static func readme() throws -> String {
        var folder = URL(filePath: #filePath).deletingLastPathComponent()
        while folder.path != "/" {
            let candidate = folder.appending(path: "README.md")
            if FileManager.default.fileExists(atPath: candidate.path) { return try String(contentsOf: candidate, encoding: .utf8) }
            folder.deleteLastPathComponent()
        }
        throw CocoaError(.fileNoSuchFile)
    }

    /// The table rows of the `## Permissions` section.
    static func rows() throws -> [Row] {
        let text = try readme()
        let start = try #require(text.range(of: "\n## Permissions\n"))
        let rest = text[start.upperBound...]
        let section = rest.range(of: "\n## ").map { rest[..<$0.lowerBound] } ?? rest
        return try section.split(separator: "\n")
            .filter { $0.hasPrefix("|") && !$0.hasPrefix("|---") && !$0.hasPrefix("| Permission |") }
            .map { line in
                let cells = line.split(separator: "|", omittingEmptySubsequences: false)
                    .dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
                #expect(cells.count == 3, "A row has Permission, Needed for and Endpoint: \(line)")
                let permission = try #require(cells.first)
                let scope = try #require(permission.firstMatch(of: /\(`([a-z-]+:[a-z]+)`\)$/)).1
                let neededFor = cells.count > 1 ? cells[1] : ""
                #expect(neededFor.hasPrefix("**Required.**") || neededFor.hasPrefix("Optional."), "\(line)")
                #expect(cells.count > 2 && cells[2].hasPrefix("`GET "), "Read only: every endpoint is a GET. \(line)")
                return Row(permission: permission, scope: String(scope), isRequired: neededFor.hasPrefix("**Required.**"))
            }
    }

    @Test func permissionsTableMatchesTheCode() throws {
        let rows = try Self.rows()
        #expect(!rows.isEmpty)

        // required rows first, then optional
        let firstOptional = rows.firstIndex { !$0.isRequired } ?? rows.endIndex
        #expect(rows[firstOptional...].allSatisfy { !$0.isRequired }, "Required rows come before optional ones")

        // every row reads only: the app’s integration never needs more
        #expect(rows.allSatisfy { $0.scope.hasSuffix(":read") })
        // each row’s name is “<Jamf Account permission> — Read”
        #expect(rows.allSatisfy { $0.permission.contains(" — Read (`") })

        let required = Set(ConnectionsModel.requiredChecks.map(\.permission))
        let optional = Set(ConnectionsModel.optionalPermissions)
        #expect(Set(rows.filter(\.isRequired).map(\.scope)) == required)
        #expect(Set(rows.filter { !$0.isRequired }.map(\.scope)) == optional)
        #expect(rows.count == Set(rows.map(\.scope)).count, "One row per permission")
    }
}
