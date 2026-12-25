@testable import AgentBuildViewer
import Foundation
import LeaseActivity
import Testing

struct TaskTextTests {
    @Test func aQueuedTaskSaysWhatItWaitsForAndWhoHoldsIt() {
        #expect(status(.queued, lease("host:compile", holders: "ABDiff build")) == "Waiting for host:compile, held by ABDiff build")
        #expect(status(.queued, lease("host:test", holders: "One", "Two")) == "Waiting for host:test, held by 2 tasks")
        // The lease was released between the two halves of an observation.
        #expect(status(.queued, lease("host:compile")) == "Waiting for host:compile")
    }

    @Test func anExecutingTaskNamesTheLeasesThatKeepOthersWaiting() {
        let compile = lease("host:compile", mode: .exclusive), cache = lease("abdiff:cache:/Users/me/ABDiff", mode: .exclusive)
        let sessions = lease("abdiff:sessions", mode: .shared)
        #expect(status(.executing, cache, sessions, compile) == "Using abdiff:cache and host:compile")
        #expect(status(.executing, sessions) == "Sharing abdiff:sessions")
    }

    @Test func aLeaseThatOutlivesItsCoordinatorIsCalledOut() {
        let orphan = task(.executing, [lease("host:compile", mode: .exclusive)], coordinatorExited: true)
        #expect(orphan.status == "Coordinator exited, still holding host:compile")
    }

    @Test func theSummaryCountsOnlyWhatThereIs() {
        let running = task(.executing, []), waiting = task(.queued, [])
        #expect(Activity(executing: [running], queued: [waiting, waiting]).summary == "1 executing, 2 queued")
        #expect(Activity(executing: [running], queued: []).summary == "1 executing")
        #expect(Activity.idle.summary == "No tasks")
    }

    private func status(_ phase: AgentTask.Phase, _ leases: Lease...) -> String { task(phase, leases).status }

    private func lease(_ name: String, mode: Lease.Mode? = nil, holders: String...) -> Lease {
        Lease(id: name, name: name, isHeld: mode != nil, mode: mode, holders: holders)
    }

    private func task(_ phase: AgentTask.Phase, _ leases: [Lease], coordinatorExited: Bool = false) -> AgentTask {
        AgentTask(
            id: ProcessIdentity(pid: 1, startedAt: .now), title: "Task", command: "", directory: nil, project: nil,
            phase: phase, phaseStart: PhaseStart(date: .now, isExact: true), leases: leases, registry: "",
            runID: nil, coordinatorExited: coordinatorExited
        )
    }
}
