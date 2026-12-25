import AgentLeaseCore
import Darwin
import Foundation

/// The leases one process took or awaits for its own work.
struct Claim: Equatable {
    var held: Set<LockID> = []
    var waiting: Set<LockID> = []
}

enum Claims {
    /// Attributes each lease to the process that asked for it.
    ///
    /// A build passes its lease descriptors to every compiler it starts, so dozens of processes can
    /// hold one lock. The one that took it is the topmost: the holder with no holder above it.
    static func attribute(
        _ references: Set<LockReference>,
        locks: [LockID: LockObservation],
        processes: [pid_t: ProcessNode]
    ) -> [pid_t: Claim] {
        var claims: [pid_t: Claim] = [:]
        for (lock, references) in Dictionary(grouping: references, by: \.lock) {
            for pid in owners(of: references.filter(\.isHeld), mode: locks[lock]?.mode, processes: processes) {
                claims[pid, default: Claim()].held.insert(lock)
            }
            // A waiting descriptor is never inherited, so its process is always the one that asked.
            for reference in references where !reference.isHeld && processes[reference.pid] != nil {
                claims[reference.pid, default: Claim()].waiting.insert(lock)
            }
        }
        return claims
    }

    private static func owners(
        of references: [LockReference], mode: LeaseMode?, processes: [pid_t: ProcessNode]
    ) -> [pid_t] {
        let holders = Set(references.map(\.pid)).filter { processes[$0] != nil }
        let topmost = holders.filter { pid in
            !ancestors(of: pid, processes: processes).contains(where: holders.contains)
        }
        // An exclusive lease has one owner. Several unrelated holders are what is left of a build
        // whose coordinator died, so the oldest stands for all of them.
        guard mode == .exclusive, topmost.count > 1 else { return Array(topmost) }
        return topmost.min { (processes[$0]!.identity.startedAt, $0) < (processes[$1]!.identity.startedAt, $1) }.map { [$0] } ?? []
    }

    private static func ancestors(of pid: pid_t, processes: [pid_t: ProcessNode]) -> [pid_t] {
        var chain: [pid_t] = []
        var next = processes[pid]?.parent
        while let parent = next, parent > 1, parent != pid, !chain.contains(parent) {
            chain.append(parent)
            next = processes[parent]?.parent
        }
        return chain
    }
}
