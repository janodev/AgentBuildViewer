import AppKit

/// How a row divides its width. Nothing else counts, so the columns only move with the window.
struct TaskColumns: Equatable {
    static let spacing: CGFloat = 12
    static let time = "≥ 599 min".width
    /// From here on the window would only add empty space.
    static let maxRowWidth: CGFloat = 928

    /// Nil while there is no room for a column. The origin then follows the title.
    let origin: CGFloat?
    let lease: CGFloat

    init(rowWidth: CGFloat, showsOrigin: Bool) {
        // Enough for most titles two levels down, for most worktrees, and for most leases.
        let title: CGFloat = 220, minOrigin: CGFloat = 124, usualLease: CGFloat = 120
        let minLease = "host:compile".width, maxLease = "unnamed resource 01234567".width
        let rest = rowWidth - title - Self.time - 2 * Self.spacing
        guard showsOrigin else {
            origin = nil
            lease = min(max(rest, minLease), maxLease)
            return
        }
        let extra = rest - minOrigin - Self.spacing - usualLease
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
