import AgentLeaseCore
import Darwin
import Foundation

/// Reports which AgentLease tasks are executing and which are queued.
///
/// Run records alone cannot answer that. Adapters publish none, and old records keep claiming to be
/// active. The open descriptors of live processes are the evidence here, and records and lock
/// metadata only add names and times.
///
/// Observing never takes a lock, so it cannot delay a build. It finds every registry in use, because
/// lock files are recognized by their path rather than by a configured location.
public actor ActivityObserver {
    /// An interrupted build needs a moment to stop everything it started. One that takes longer than
    /// this has left something behind.
    private static let shutdownTime: TimeInterval = 5

    private let controlRoot: String?
    private let isWatched: @Sendable (_ registry: String) -> Bool
    /// When each coordinator that left something behind was first missed.
    private var departures: [ProcessIdentity: PhaseStart] = [:]
    private var names = ResourceNames()
    private var projects: [String: Project] = [:]
    private var records: [String: RunRecordIndex] = [:]
    private var systemProcesses = SystemProcesses()
    private var timeline = PhaseTimeline()
    private var waits: [String: WaitRecordIndex] = [:]

    public init(controlRoot: String? = nil, watching isWatched: @escaping @Sendable (_ registry: String) -> Bool) {
        self.controlRoot = controlRoot
        self.isWatched = isWatched
    }

    public func observe() -> Activity {
        let now = Date()
        let livePIDs = Set(Kernel.userProcessIDs())
        let candidates = Kernel.lockReferences(of: systemProcesses.removed(from: livePIDs))
        let registries = Set(candidates.map(\.lock.registry)).filter { isWatched($0) && Self.isRegistry($0) }
        let references = candidates.filter { registries.contains($0.lock.registry) }
        let processes = Self.processes(of: references)
        let locks = Set(references.map(\.lock)).reduce(into: [:]) { $0[$1] = LockObservation(reading: $1) }
        let claims = Claims.attribute(references, locks: locks, processes: processes)

        refreshRecords(of: registries, claims: claims, processes: processes, livePIDs: livePIDs)
        names.learn(locks.values.compactMap(\.metadata?.resourceName))

        var drafts: [ProcessIdentity: Draft] = [:]
        for (pid, claim) in claims.sorted(by: { $0.key < $1.key }) {
            guard let node = processes[pid] else { continue }
            let process = node.identity
            let draft = draft(node, claim: claim, locks: locks)
            var id = process
            // What is left of a build is still the same task. If several processes are left, with
            // different leases, only one of them can take its place.
            if !timeline.knows(process), let build = draft.departedCoordinator.flatMap(timeline.task(of:)),
               drafts[build] == nil { id = build }
            drafts[id] = draft
        }
        departures = drafts.filter { $0.value.departedCoordinator != nil }.reduce(into: [:]) { result, entry in
            result[entry.key] = departures[entry.key] ?? PhaseStart(date: now, isExact: timeline.knows(entry.key))
        }
        let holders = drafts.reduce(into: [LockID: [ProcessIdentity]]()) { result, entry in
            for lock in entry.value.claim.held { result[lock, default: []].append(entry.key) }
        }
        let tasks = drafts.map { task($0, $1, locks: locks, holders: holders, now: now) }
        timeline.finishObservation(of: tasks.map(\.id), now: now)
        return Activity(tasks: tasks.sorted { ($0.phaseStart.date, $0.id.pid) < ($1.phaseStart.date, $1.id.pid) })
    }

    // MARK: - Describing tasks

    /// What is known about a task before looking at the others.
    private struct Draft {
        let pid: pid_t
        let claim: Claim
        let title: String
        let arguments: [String]
        let directory: String?
        let project: Project?
        let record: RunRecordIndex.Entry?
        /// When the current wait began, if the registry says so.
        let waitingSince: Date?
        let wait: WaitRecord?
        let waitRegistry: String?
        let isPause: Bool
        let isStopped: Bool
        /// The process that took the leases, if it is gone and `pid` is something it started.
        let departedCoordinator: pid_t?
    }

    private func draft(_ node: ProcessNode, claim: Claim, locks: [LockID: LockObservation]) -> Draft {
        let process = node.identity
        let digests = Set(claim.held.union(claim.waiting).map(\.digest))
        let record = Set(claim.held.union(claim.waiting).map(\.registry)).lazy
            .compactMap { self.records[$0]?.entry(for: process, digests: digests) }.first
        let waitingSince = claim.waiting.compactMap { waits[$0.registry]?.start(for: process, digests: [$0.digest]) }.min()
        let owners = claim.held.compactMap { locks[$0]?.owner }
        // A task can hold a slot in one registry and wait for a host lease in another.
        let observed = Set(claim.waiting.map(\.registry)).compactMap { registry in
            let pending = Set(claim.waiting.filter { $0.registry == registry }.map(\.digest))
            return waits[registry]?.liveWait(for: process, digests: pending).map { (record: $0, registry: registry) }
        }.min { $0.record.precedes($1.record) }
        let wait = observed?.record
        let isPause = wait?.isPause == true || claim.held.contains { lock in
            guard let owner = locks[lock]?.owner, owner.label == "Pause", owner.coordinatorPID == process.pid else {
                return false
            }
            return PauseSession.activeID(stateRoot: lock.registry) == owner.runID
        }
        let localPause = isPause && (controlRoot == nil || claim.held.union(claim.waiting).contains { $0.registry == controlRoot })
        let phase = claim.waiting.isEmpty ? "Paused" : "Pausing"
        let pauseTitle = localPause ? phase : phase + " (other registry)"
        let arguments = CommandText.requested(Kernel.arguments(of: process.pid))
        let directory = record?.record.workingDirectory ?? Kernel.workingDirectory(of: process.pid)
        let project = directory.flatMap(project(at:))
        // An adapter labels each phase it runs. The label of its first lease describes the whole task.
        let label = record?.record.label ?? wait?.label ?? owners.min { $0.acquiredAt < $1.acquiredAt }?.label
        let coordinators = owners.map(\.coordinatorPID) + [record?.record.coordinatorPID].compactMap(\.self)
        return Draft(
            pid: process.pid,
            claim: claim,
            title: isPause ? pauseTitle : CommandText.title(arguments, label: label, project: project?.name),
            arguments: arguments,
            directory: directory,
            project: isPause ? nil : project,
            record: record,
            waitingSince: wait.flatMap { RunRecordIndex.date($0.startedAt) } ?? waitingSince,
            wait: wait,
            waitRegistry: observed?.registry,
            isPause: localPause,
            isStopped: node.isStopped,
            departedCoordinator: coordinators.first { $0 != process.pid && Kernel.process($0) == nil }
        )
    }

    private func task(
        _ id: ProcessIdentity, _ draft: Draft, locks: [LockID: LockObservation],
        holders: [LockID: [ProcessIdentity]], now: Date
    ) -> AgentTask {
        let leases = draft.claim.held.union(draft.claim.waiting).map { lock in
            let requested = draft.wait?.resourceLeases.first {
                lock.registry == draft.waitRegistry && $0.resource.lockDigest == lock.digest
            }
            let compatible = requested?.mode == .shared && locks[lock]?.mode == .shared
            return Lease(
                id: lock,
                name: names[lock.digest],
                isHeld: draft.claim.held.contains(lock),
                mode: locks[lock]?.mode,
                holders: compatible ? [] : (holders[lock] ?? []).filter { $0 != id }.sorted { ($0.startedAt, $0.pid) < ($1.startedAt, $1.pid) }
            )
        }
        let departure = departures[id].flatMap { now.timeIntervalSince($0.date) < Self.shutdownTime ? nil : $0 }
        return AgentTask(
            id: id,
            title: draft.title,
            pid: draft.pid,
            executable: draft.arguments.first.map(CommandText.name) ?? "unknown",
            command: CommandText.text(draft.arguments),
            directory: draft.directory,
            project: draft.project,
            phaseStart: departure ?? phaseStart(id, draft, locks: locks, now: now),
            leases: leases.sorted { ($0.displayName, $0.id.registry) < ($1.displayName, $1.id.registry) },
            runID: draft.record?.record.runID,
            hasEnded: departure != nil,
            wait: draft.wait,
            waitRegistry: draft.waitRegistry,
            isPause: draft.isPause,
            isStopped: draft.isStopped
        )
    }

    /// When the task began to execute or to wait, going by the registry where it says so.
    private func phaseStart(
        _ id: ProcessIdentity, _ draft: Draft, locks: [LockID: LockObservation], now: Date
    ) -> PhaseStart {
        guard draft.claim.waiting.isEmpty else {
            // Without a wait record, only a task that holds nothing yet is known to have waited since it
            // asked to run.
            let asked = draft.claim.held.isEmpty ? draft.record?.startedAt : nil
            let evidence = (draft.waitingSince ?? asked).map { PhaseStart(date: $0, isExact: true) }
            return timeline.start(of: id, phase: .queued, waitID: draft.wait?.id, evidence: evidence, now: now)
        }
        // The later of getting its last exclusive lease and starting its command is when
        // everything was in place. A shared lease only says that it was in place by then.
        let held = draft.claim.held.compactMap { locks[$0] }
        let started = draft.record.flatMap { $0.record.state == .acquiring ? nil : $0.modified }
        let exact = (held.filter { $0.owner != nil }.map(\.modified) + [started].compactMap(\.self)).max()
        let evidence = (exact ?? held.map(\.modified).max()).map { PhaseStart(date: $0, isExact: exact != nil) }
        return timeline.start(of: id, phase: .executing, evidence: evidence, now: now)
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
        waits = waits.filter { registries.contains($0.key) }
        guard let earliest = claims.keys.compactMap({ processes[$0]?.identity.startedAt }).min() else { return }
        for registry in registries {
            var index = records[registry] ?? RunRecordIndex(registry: registry)
            index.refresh(since: earliest, livePIDs: livePIDs)
            names.learn(index.resourceNames)
            records[registry] = index
            var waits = waits[registry] ?? WaitRecordIndex(registry: registry)
            waits.refresh()
            names.learn(waits.resourceNames)
            self.waits[registry] = waits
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
