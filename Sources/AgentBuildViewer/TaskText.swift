import Foundation
import LeaseActivity

// The wording shared by the window and the menu bar.

extension Activity {
    /// For example, "1 executing, 2 queued".
    var summary: String {
        if let pause { return pause.title }
        guard !isIdle else { return "No tasks" }
        return [(ended.count, "ended"), (executing.count, "executing"), (queued.count, "queued")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
    }

    /// What a line of the table says, including by its place, for someone who cannot see it.
    func spokenDescription(of task: AgentTask) -> String {
        var parts = [task.name, task.phase.label]
        if task.isStopped { parts.append("stopped") }
        if task.isPromoted { parts.append("Run Next") }
        else if task.isHighPriority { parts.append("high priority") }
        let held = task.leases.filter(\.isHeld).names.listed
        switch task.phase {
        case .ended: parts.append("\(held) still held by \(task.executable)")
        case .executing: parts.append("using \(held)")
        case .queued:
            guard let lease = task.blockingLease else { break }
            let holders = holders(of: lease).map(\.name)
            parts.append("waiting for \(lease.shortName)")
            if !holders.isEmpty { parts.append("held by \(holders.listed)") }
        }
        let waiting = waiting(for: task).count
        if waiting > 0 { parts.append("\(waiting) waiting") }
        return parts.joined(separator: ", ")
    }
}

extension AgentTask {
    /// Where the task runs, as far as the title does not say so: its project, and always its worktree.
    var origin: String? {
        guard let project else { return nil }
        let word = "\\b\(NSRegularExpression.escapedPattern(for: project.name))\\b"
        let isNamed = title.range(of: word, options: [.regularExpression, .caseInsensitive]) != nil
        return isNamed ? project.worktree : project.label
    }

    /// The title, with what it takes to tell apart the same task in two worktrees.
    var name: String { origin.map { "\(title) (\($0))" } ?? title }
}

extension AgentTask.Phase {
    var label: String {
        switch self {
        case .ended: "Ended"
        case .executing: "Executing"
        case .queued: "Queued"
        }
    }
}

extension Project {
    var label: String { worktree.map { "\(name), \($0)" } ?? name }
}

extension [Lease] {
    /// Each name once. The resources without a name are only worth a mention if there is nothing else.
    var names: [String] {
        let named = filter { $0.name != nil }
        return (named.isEmpty ? self : named).map(\.shortName).reduce(into: []) { names, name in
            if !names.contains(name) { names.append(name) }
        }
    }
}

extension [String] {
    /// The app is in English, so its lists are too, whatever the system language.
    var listed: String { formatted(.list(type: .and).locale(Locale(identifier: "en_US"))) }
}
