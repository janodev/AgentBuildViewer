import AgentLeaseCore
import Darwin
import Foundation

/// Reports which AgentLease tasks are executing and which are queued.
///
/// Run records alone cannot answer that. Adapters take leases through `AgentBuildCore` without
/// publishing one, and old records keep claiming to be active. The open descriptors of live
/// processes are the evidence here, and records and lock metadata only add names and times.
///
/// Observing never takes a lock, so it cannot delay a build. It covers every registry in use,
/// because lock files are recognized by their path rather than by a configured location.
public actor ActivityObserver {
    private var names = ResourceNames()
    private var projects: [String: Project] = [:]
    private var records: [String: RunRecordIndex] = [:]
    private var systemProcesses = SystemProcesses()
    private var timeline = PhaseTimeline()

    public init() {}

    public func observe() -> Activity {
        let now = Date()
        let livePIDs = Set(Kernel.userProcessIDs())
        let candidates = Kernel.lockReferences(of: systemProcesses.removed(from: livePIDs))
        let registries = Set(candidates.map(\.lock.registry)).filter(Self.isRegistry)
        let references = candidates.filter { registries.contains($0.lock.registry) }
        let processes = Self.processes(of: references)
        let locks = Set(references.map(\.lock)).reduce(into: [:]) { $0[$1] = LockObservation(reading: $1) }
        let claims = Claims.attribute(references, locks: locks, processes: processes)

        refreshRecords(of: registries, claims: claims, processes: processes, livePIDs: livePIDs)
        names.learn(locks.values.compactMap(\.metadata?.resourceName))

        let drafts = claims.compactMap { pid, claim in
            processes[pid].map { draft($0.identity, claim: claim, locks: locks) }
        }
        let holders = drafts.reduce(into: [LockID: [Draft]]()) { result, draft in
            for lock in draft.claim.held { result[lock, default: []].append(draft) }
        }
        let tasks = drafts.map { task($0, locks: locks, holders: holders, now: now) }
        timeline.finishObservation(of: tasks.map(\.id), now: now)

        let sorted = tasks.sorted { ($0.phaseStart.date, $0.id.pid) < ($1.phaseStart.date, $1.id.pid) }
        return Activity(executing: sorted.filter { $0.phase == .executing }, queued: sorted.filter { $0.phase == .queued })
    }

    // MARK: - Describing tasks

    /// What is known about a task before looking at the others.
    private struct Draft {
        let id: ProcessIdentity
        let claim: Claim
        let title: String
        let command: String
        let directory: String?
        let record: RunRecordIndex.Entry?
        let coordinatorExited: Bool

        var phase: AgentTask.Phase { claim.waiting.isEmpty ? .executing : .queued }
    }

    private func draft(_ id: ProcessIdentity, claim: Claim, locks: [LockID: LockObservation]) -> Draft {
        let digests = Set(claim.held.union(claim.waiting).map(\.digest))
        let record = Set(claim.held.union(claim.waiting).map(\.registry)).lazy
            .compactMap { self.records[$0]?.entry(for: id, digests: digests) }.first
        let owners = claim.held.compactMap { locks[$0]?.owner }
        let arguments = Kernel.arguments(of: id.pid)
        let requested = CommandText.requested(arguments)
        // An adapter labels each phase it runs. The label of its first lease describes the whole task.
        let label = record?.record.label ?? owners.min { $0.acquiredAt < $1.acquiredAt }?.label
        let coordinators = owners.map(\.coordinatorPID) + [record?.record.coordinatorPID].compactMap(\.self)
        return Draft(
            id: id,
            claim: claim,
            title: label ?? CommandText.title(requested),
            command: CommandText.line(requested),
            directory: record?.record.workingDirectory ?? Kernel.workingDirectory(of: id.pid),
            record: record,
            coordinatorExited: coordinators.contains { $0 != id.pid && Kernel.process($0) == nil }
        )
    }

    private func task(
        _ draft: Draft, locks: [LockID: LockObservation], holders: [LockID: [Draft]], now: Date
    ) -> AgentTask {
        let leases = draft.claim.held.union(draft.claim.waiting).map { lock in
            Lease(
                id: lock.digest,
                name: names[lock.digest],
                isHeld: draft.claim.held.contains(lock),
                mode: locks[lock]?.mode,
                holders: (holders[lock] ?? []).filter { $0.id != draft.id }.map(\.title).sorted()
            )
        }
        return AgentTask(
            id: draft.id,
            title: draft.title,
            command: draft.command,
            directory: draft.directory,
            project: draft.directory.flatMap(project),
            phase: draft.phase,
            phaseStart: timeline.start(
                of: draft.id, phase: draft.phase, evidence: Self.phaseEvidence(draft, locks: locks), now: now
            ),
            leases: leases.sorted { ($0.displayName, $0.id) < ($1.displayName, $1.id) },
            registry: (draft.claim.held.first ?? draft.claim.waiting.first)?.registry ?? "",
            runID: draft.record?.record.runID,
            coordinatorExited: draft.coordinatorExited
        )
    }

    /// What the registry says about when the current phase began.
    private static func phaseEvidence(_ draft: Draft, locks: [LockID: LockObservation]) -> PhaseStart? {
        switch draft.phase {
        case .queued:
            // Only a task that holds nothing yet has been waiting since it asked to run.
            return draft.claim.held.isEmpty ? draft.record.map { PhaseStart(date: $0.startedAt, isExact: true) } : nil
        case .executing:
            // The later of getting its last exclusive lease and starting its command is when
            // everything was in place. A shared lease only says that it was in place by then.
            let held = draft.claim.held.compactMap { locks[$0] }
            let started = draft.record.flatMap { $0.record.state == .acquiring ? nil : $0.modified }
            let exact = (held.filter { $0.owner != nil }.map(\.modified) + [started].compactMap(\.self)).max()
            return (exact ?? held.map(\.modified).max()).map { PhaseStart(date: $0, isExact: exact != nil) }
        }
    }

    private func project(at directory: String) -> Project? {
        if let known = projects[directory] { return known }
        let project = Project(containing: directory)
        projects[directory] = project
        return project
    }

    // MARK: - Reading registries

    private func refreshRecords(
        of registries: Set<String>, claims: [pid_t: Claim], processes: [pid_t: ProcessNode], livePIDs: Set<pid_t>
    ) {
        records = records.filter { registries.contains($0.key) }
        guard let earliest = claims.keys.compactMap({ processes[$0]?.identity.startedAt }).min() else { return }
        for registry in registries {
            var index = records[registry] ?? RunRecordIndex(registry: registry)
            index.refresh(since: earliest, livePIDs: livePIDs)
            names.learn(index.resourceNames)
            records[registry] = index
        }
    }

    private static func isRegistry(_ path: String) -> Bool {
        access(path + "/" + RegistryGate.fileName, F_OK) == 0 && access(path + "/runs", F_OK) == 0
    }

    /// The processes that have lock files open, and all their ancestors.
    private static func processes(of references: Set<LockReference>) -> [pid_t: ProcessNode] {
        var nodes: [pid_t: ProcessNode] = [:]
        for pid in Set(references.map(\.pid)) {
            var next = pid
            while next > 1, nodes[next] == nil, let node = Kernel.process(next) {
                nodes[next] = node
                next = node.parent
            }
        }
        return nodes
    }
}
