import LeaseActivity

/// A line of the table that the window and the menu bar panel share.
struct TaskLine: Identifiable {
    let task: AgentTask
    /// One entry for each task above this one that keeps it waiting, the outermost first: whether
    /// more tasks wait there after this line.
    let nesting: [Bool]
    let isBlocking: Bool
    /// What the task uses or waits for. Nil if the line it hangs from already says so.
    let lease: String?
    let note: String?

    var id: AgentTask.ID { task.id }

    /// Keep a selection tied to the task, but never let SwiftUI retarget
    /// an open context menu when this process queues for its next phase.
    struct MenuID: Hashable {
        let process: AgentTask.ID
        let wait: String?
    }

    var menuID: MenuID { MenuID(process: id, wait: task.wait?.id) }
}

extension Activity {
    /// Every task once. One that waits hangs from the task in its way, so its place says why it waits.
    var lines: [TaskLine] {
        // Several tasks can share the lease that another one waits for. It hangs from the one that has
        // been at it longest.
        let blocked = Dictionary(grouping: queued) { $0.blockingLease.flatMap { holders(of: $0).first?.id } }
        var lines: [TaskLine] = []
        var listed: Set<AgentTask.ID> = []

        func list(_ task: AgentTask, under parent: TaskLine?, nesting: [Bool]) {
            guard listed.insert(task.id).inserted else { return }
            let waiting = blocked[task.id, default: []].filter { !listed.contains($0.id) }
            let lease = (task.phase == .queued ? task.blockingLease : mainLease(of: task))?.shortName
            let line = TaskLine(
                task: task, nesting: nesting, isBlocking: !waiting.isEmpty,
                lease: lease == parent?.lease ? nil : lease, note: note(on: task, under: parent?.task)
            )
            lines.append(line)
            for (index, next) in waiting.enumerated() {
                list(next, under: line, nesting: nesting + [index < waiting.count - 1])
            }
        }

        // The last of these only matters for tasks that wait for each other, which hang from nothing.
        for task in ended + executing + blocked[nil, default: []] + queued { list(task, under: nil, nesting: []) }
        // A tree can put a low-priority sibling before an earlier waiter
        // under another holder. Keep the order and spell out the dependency.
        let ordered = queued
        if ordered.contains(where: { $0.wait != nil }),
           lines.filter({ $0.task.phase == .queued }).map(\.id) != ordered.map(\.id) {
            return (ended + executing + ordered).map { task in
                let lease = task.phase == .queued ? task.blockingLease : mainLease(of: task)
                return TaskLine(task: task, nesting: [], isBlocking: false, lease: lease?.shortName,
                                note: note(on: task, under: nil))
            }
        }
        return lines
    }

    /// The lease to name for a task that is not waiting: one that others want, if there is any. The
    /// ones without a path come first, because any project can want them.
    private func mainLease(of task: AgentTask) -> Lease? {
        let held = task.leases.filter(\.isHeld)
        let wanted = held.filter { lease in queued.contains { $0.blockingLease?.id == lease.id } }
        let choices = wanted.isEmpty ? held : wanted
        return choices.first { $0.name == $0.shortName } ?? choices.first { $0.mode == .exclusive } ?? choices.first
    }

    /// What the place of the line does not say.
    private func note(on task: AgentTask, under parent: AgentTask?) -> String? {
        // In the order of `pgrep -l`, which also keeps the identifier in sight when the rest is cut.
        if task.phase == .ended { return "\(task.pid) \(task.executable)" }
        guard task.phase == .queued, let lease = task.blockingLease else { return nil }
        let holders = holders(of: lease)
        if parent != nil { return holders.count > 1 ? "+\(holders.count - 1) more" : nil }
        // Tasks that wait for each other hang from nothing.
        if let first = holders.first { return "behind \(first.name)" }
        // Courtesy can leave a resource free while a task waits.
        if task.wait?.current?.mode == .shared && lease.mode == .shared { return nil }
        return lease.mode == nil ? nil : "holder unknown"
    }
}
