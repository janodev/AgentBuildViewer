import AgentLeaseCore
import Darwin
import Foundation
@testable import LeaseActivity
import Testing

struct ActivityTests {
    @Test func aTaskIsQueuedForTheFirstLeaseThatSomethingElseHolds() {
        // AgentLease opens every lock before acquiring them in order, so a free one can look pending.
        let queued = task(1, [lease("a", held: false, mode: nil), lease("b", held: false), lease("c", held: false), lease("d", held: true)])
        #expect(queued.phase == .queued)
        #expect(queued.blockingLease?.name == "b")
        #expect(task(2, [lease("a", held: true)]).phase == .executing)
        #expect(task(3, [lease("a", held: true)], hasEnded: true).phase == .ended)
    }

    @Test func aTaskKnowsWhoWaitsForIt() {
        let activity = Activity(tasks: [
            task(1, [lease("a", held: true)]),
            task(2, [lease("a", held: false, by: 1)]),
            task(3, [lease("b", held: false, by: 4)]),
            task(4, [lease("a", held: false, by: 1), lease("b", held: true)]),
            // The same resource in another registry is another lease.
            task(5, [lease("a", held: false, by: 6, registry: "/other")]),
            task(6, [lease("a", held: true, registry: "/other")])
        ])
        #expect(activity.waiting(for: activity.tasks[0]).map(\.pid) == [2, 4])
        // A task can wait and be in the way at the same time.
        #expect(activity.waiting(for: activity.tasks[3]).map(\.pid) == [3])
        #expect(activity.waiting(for: activity.tasks[5]).map(\.pid) == [5])
    }

    private func lease(
        _ name: String, held: Bool, mode: LeaseMode? = .exclusive, by holder: pid_t? = nil, registry: String = "/registry"
    ) -> Lease {
        Lease(
            id: LockID(registry: registry, digest: name), name: name, isHeld: held, mode: mode,
            holders: holder.map { [identity($0)] } ?? []
        )
    }

    private func task(_ pid: pid_t, _ leases: [Lease], hasEnded: Bool = false) -> AgentTask {
        AgentTask(
            id: identity(pid), title: "", pid: pid, executable: "", command: "", directory: nil, project: nil,
            phaseStart: PhaseStart(date: .now, isExact: true), leases: leases, runID: nil, hasEnded: hasEnded
        )
    }

    private func identity(_ pid: pid_t) -> ProcessIdentity {
        ProcessIdentity(pid: pid, startedAt: Date(timeIntervalSince1970: Double(pid)))
    }
}
