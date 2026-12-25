import AppKit

/// How a row divides its width. Nothing else counts, so the columns only move with the window.
struct TaskColumns: Equatable {
    static let time = "≥ 599 min".width
    /// From here on the window would only add empty space.
    static let maxRowWidth: CGFloat = 952

    /// Nil while there is no room for a column. The origin then follows the title.
    let origin: CGFloat?
    let lease: CGFloat
    /// Whether all texts keep to their columns, which takes some room. Otherwise a title goes on where
    /// a row has no lease.
    let isDivided: Bool

    var spacing: CGFloat { isDivided ? Self.dividedSpacing : 12 }

    /// Where the lines between the columns are, from the end of the row.
    var dividers: [CGFloat] {
        guard isDivided else { return [] }
        let last = Self.time + spacing + lease + spacing / 2
        return [last] + (origin.map { [last + spacing + $0] } ?? [])
    }

    private static let dividedSpacing: CGFloat = 20

    init(rowWidth: CGFloat, showsOrigin: Bool) {
        // Enough for most titles two levels down, for most worktrees, and for most leases.
        let title: CGFloat = 220, minOrigin: CGFloat = 124, usualLease: CGFloat = 120
        let minLease = "host:compile".width, maxLease = "unnamed resource 01234567".width
        let rest = rowWidth - title - Self.time - 2 * Self.dividedSpacing
        guard showsOrigin else {
            origin = nil
            isDivided = rest >= minLease
            lease = min(max(rest, minLease), maxLease)
            return
        }
        let extra = rest - minOrigin - Self.dividedSpacing - usualLease
        isDivided = extra >= 0
        // A project and its worktree can take 340 points.
        origin = extra < 0 ? nil : min(minOrigin + extra * 0.6, 340)
        lease = min(max(usualLease + (extra < 0 ? extra : extra * 0.2), minLease), maxLease)
    }
}

private extension String {
    var width: CGFloat {
        let size = NSFont.preferredFont(forTextStyle: .body).pointSize
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
        return (self as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }
}
