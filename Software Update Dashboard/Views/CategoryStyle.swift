import JTKit
import SwiftUI

/// How a category looks, everywhere it appears.
extension StatusCategory {
    var badgeStyle: StatusBadge.Style {
        switch self {
        case .onTarget: .success
        case .inProgress, .otherUpdate: .info
        case .failed: .failure
        case .notStarted, .noActivity: .attention
        case .unsupported, .offline, .noReport, .targetUnknown: .neutral
        // not measured because its status couldn’t be read: something to look at
        case .notRead: .attention
        }
    }

    var systemImage: String {
        switch self {
        case .onTarget: "checkmark.circle.fill"
        case .inProgress: "arrow.down.circle"
        case .otherUpdate: "arrow.triangle.branch"
        case .failed: "xmark.octagon"
        case .notStarted: "pause.circle"
        case .unsupported: "nosign"
        case .noActivity: "moon.zzz"
        case .offline: "wifi.slash"
        case .noReport: "questionmark.circle"
        case .targetUnknown: "scope"
        case .notRead: "exclamationmark.arrow.circlepath"
        }
    }
}

extension ProgressGroup {
    var color: Color {
        switch self {
        case .onTarget: .green
        case .updating: .blue
        case .needsAttention: .orange
        case .noActivity: .purple
        case .excluded: .gray
        }
    }
}

extension ProgressGroup {
    /// A count of the group as a card’s line says it: “5 need attention”.
    func countText(_ count: Int) -> String {
        switch self {
        case .onTarget: "\(count) on target"
        case .updating: "\(count) updating"
        case .needsAttention: count == 1 ? "1 needs attention" : "\(count) need attention"
        case .noActivity: "\(count) no activity"
        case .excluded: "\(count) not updatable"
        }
    }
}

extension CategoryCounts {
    /// The line under an Overview card’s bar: the bar’s groups that aren’t
    /// zero, other than on target (the card says that above it), e.g.
    /// “5 need attention · 3 not updatable”; nil when there are none.
    var barGroupsLine: String? {
        let parts = ProgressGroup.allCases
            .filter { $0 != .onTarget }
            .compactMap { group -> String? in
                let count = group.count(in: self)
                return count > 0 ? group.countText(count) : nil
            }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// “72%”, “99.6%” or “–” (`shareText`).
    var percentText: String {
        percentOnTarget.map { Self.shareText($0) } ?? "–"
    }

    /// A share on target as the window, the menu bar item, notifications and
    /// the summary all write it: up to one decimal, rounded down (“99.9%”
    /// for 1,999 of 2,000), so “100%” only when every device is on target.
    nonisolated static func shareText(_ percent: Double, locale: Locale = .autoupdatingCurrent) -> String {
        let shown = (percent * 10 + 1e-9).rounded(.down) / 10
        return "\(shown.formatted(.number.precision(.fractionLength(0...1)).locale(locale)))%"
    }
}
