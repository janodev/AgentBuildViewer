import Foundation
import LeaseActivity

// The wording shared by the window and the menu bar.

extension Activity {
    /// For example, "1 executing, 2 queued".
    var summary: String {
        guard !isIdle else { return "No tasks" }
        return [(executing.count, "executing"), (queued.count, "queued")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    }
}

extension AgentTask {
    /// Where the task comes from: its project and command.
    var origin: String {
        [project?.label, command].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What the task is using, or what it is waiting for.
    var status: String {
        switch phase {
        case .queued:
            guard let lease = blockingLease else { return "Waiting" }
            return switch lease.holders.count {
            case 0: "Waiting for \(lease.shortName)"
            case 1: "Waiting for \(lease.shortName), held by \(lease.holders[0])"
            default: "Waiting for \(lease.shortName), held by \(lease.holders.count) tasks"
            }
        case .executing:
            // Exclusive leases are the ones that keep other tasks waiting, so they matter most.
            let exclusive = leases.filter { $0.mode == .exclusive }
            let names = (exclusive.isEmpty ? leases : exclusive).map(\.shortName).listed
            if coordinatorExited { return "Coordinator exited, still holding \(names)" }
            return exclusive.isEmpty ? "Sharing \(names)" : "Using \(names)"
        }
    }
}

extension Project {
    var label: String { worktree.map { "\(name) (\($0))" } ?? name }
}

extension [String] {
    /// The app is in English, so its lists are too, whatever the system language.
    var listed: String { formatted(.list(type: .and).locale(Locale(identifier: "en_US"))) }
}
