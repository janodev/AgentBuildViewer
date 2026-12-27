import AgentLeaseCore
import Darwin
import Foundation
import LeaseActivity

func lease(_ name: String, mode: Lease.Mode = .exclusive) -> Lease {
    Lease(id: LockID(registry: "/registry", digest: name), name: name, isHeld: true, mode: mode, holders: [])
}

func awaited(_ lease: Lease, _ holders: [AgentTask.ID]) -> Lease {
    Lease(id: lease.id, name: lease.name, isHeld: false, mode: holders.isEmpty ? nil : lease.mode, holders: holders)
}

func task(
    _ pid: pid_t, _ title: String, _ leases: [Lease], project: Project? = nil, hasEnded: Bool = false, wait: WaitRecord? = nil
) -> AgentTask {
    AgentTask(
        id: identity(pid), title: title, pid: pid,
        executable: "swift", command: "", directory: nil, project: project,
        phaseStart: PhaseStart(date: .now, isExact: true), leases: leases, runID: nil, hasEnded: hasEnded, wait: wait
    )
}

func identity(_ pid: pid_t) -> ProcessIdentity {
    ProcessIdentity(pid: pid, startedAt: Date(timeIntervalSince1970: Double(pid)))
}
