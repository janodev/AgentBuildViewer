import AgentLeaseCore
import Darwin
import Foundation

/// The tasks coordinated through AgentLease at one moment.
public struct Activity: Equatable, Sendable {
    /// Observation order. Use queued for admission order.
    public let tasks: [AgentTask]

    public static let idle = Activity(tasks: [])

    public var isIdle: Bool { tasks.isEmpty }
    public var ended: [AgentTask] { tasks.filter { $0.phase == .ended } }
    public var executing: [AgentTask] { tasks.filter { $0.phase == .executing } }
    public var queued: [AgentTask] {
        tasks.filter { $0.phase == .queued }.sorted { lhs, rhs in
            // A stopped coordinator keeps its ticket, but cannot take a turn until continued.
            if lhs.isStopped != rhs.isStopped { return !lhs.isStopped }
            guard let left = lhs.wait else { return false }
            guard let right = rhs.wait else { return true }
            return left.precedes(right)
        }
    }

    public var pause: AgentTask? { tasks.first { $0.isPause } }

    public init(tasks: [AgentTask]) {
        self.tasks = tasks
    }

    public func task(_ id: AgentTask.ID?) -> AgentTask? {
        tasks.first { $0.id == id }
    }

    /// The tasks that hold `lease`, the ones that wait themselves last. Several can share one.
    public func holders(of lease: Lease) -> [AgentTask] {
        (ended + executing + queued).filter { lease.holders.contains($0.id) }
    }

    /// The queued tasks that cannot go on until `task` releases a lease.
    public func waiting(for task: AgentTask) -> [AgentTask] {
        queued.filter { $0.blockingLease?.holders.contains(task.id) == true }
    }
}

/// A process identifier can be reused, so identity includes the start time.
public struct ProcessIdentity: Hashable, Sendable {
    public let pid: pid_t
    public let startedAt: Date

    public init(pid: pid_t, startedAt: Date) {
        self.pid = pid
        self.startedAt = startedAt
    }
}

/// Both pieces come from one observed wait. A process, task or row can outlive it.
public struct PromotionTarget: Hashable, Sendable {
    public let registry: String
    public let waitID: UUID
}

/// The work of one process that takes leases, such as one `agentbuild` invocation.
public struct AgentTask: Equatable, Identifiable, Sendable {
    public enum Phase: Sendable {
        /// The process that took the leases is gone, but something it started still holds them.
        case ended
        case executing
        case queued
    }

    /// The process that asked for the leases, even after it is gone.
    public let id: ProcessIdentity
    public let title: String
    /// The process that holds or awaits the leases now. It differs from `id` only when that one is gone.
    public let pid: pid_t
    public let executable: String
    public let command: String
    public let directory: String?
    public let project: Project?
    public let phaseStart: PhaseStart
    public let leases: [Lease]
    /// The AgentLease run, for tasks that publish a run record.
    public let runID: String?
    public let hasEnded: Bool
    public let wait: WaitRecord?
    public let waitRegistry: String?
    public let isPause: Bool
    public let isStopped: Bool
    public var isHighPriority: Bool { wait?.isPause != true && wait?.priority == .high }
    public var isPromoted: Bool { wait?.isPromoted == true }

    public var promotionTarget: PromotionTarget? {
        guard phase == .queued, !isStopped, !isPause, let wait, wait.isPause == false, !wait.isPromoted,
              wait.coordinatorPID == pid, let registry = waitRegistry,
              let id = wait.id.flatMap(UUID.init(uuidString:)), let resource = wait.current?.resource,
              leases.contains(where: { !$0.isHeld && $0.id.registry == registry && $0.id.digest == resource.lockDigest })
        else { return nil }
        return PromotionTarget(registry: registry, waitID: id)
    }

    public init(
        id: ProcessIdentity, title: String, pid: pid_t, executable: String, command: String, directory: String?,
        project: Project?, phaseStart: PhaseStart, leases: [Lease], runID: String?, hasEnded: Bool,
        wait: WaitRecord? = nil, waitRegistry: String? = nil, isPause: Bool = false, isStopped: Bool = false
    ) {
        self.id = id
        self.title = title
        self.pid = pid
        self.executable = executable
        self.command = command
        self.directory = directory
        self.project = project
        self.phaseStart = phaseStart
        self.leases = leases
        self.runID = runID
        self.hasEnded = hasEnded
        self.wait = wait
        self.waitRegistry = waitRegistry
        self.isPause = isPause
        self.isStopped = isStopped
    }

    /// A task with anything left to wait for is queued, even if it already holds other leases.
    public var phase: Phase {
        if hasEnded { return .ended }
        return blockingLease == nil ? .executing : .queued
    }

    /// The lease that keeps the task waiting. AgentLease acquires in name order, so among several
    /// contended leases it is the first.
    public var blockingLease: Lease? {
        let waiting = leases.filter { !$0.isHeld }
        if let current = wait?.current, let lease = waiting.first(where: {
            $0.id.digest == current.resource.lockDigest && (waitRegistry == nil || $0.id.registry == waitRegistry)
        }) {
            return lease
        }
        return waiting.first { $0.mode != nil } ?? waiting.first
    }
}

public struct PhaseStart: Equatable, Sendable {
    public let date: Date
    /// False when the phase was already under way at the first observation and left no record of
    /// when it began. The real start is then `date` or earlier.
    public let isExact: Bool

    public init(date: Date, isExact: Bool) {
        self.date = date
        self.isExact = isExact
    }
}

/// A task's claim on one named resource, whether granted or pending.
public struct Lease: Equatable, Identifiable, Sendable {
    public typealias Mode = LeaseMode

    public let id: LockID
    /// Nil when only adapters have shared the resource, since they do not record its name.
    public let name: String?
    public let isHeld: Bool
    /// The mode in which the resource is held right now, by this task or by others. Nil when it is free.
    public let mode: Mode?
    /// The other tasks that hold the resource.
    public let holders: [AgentTask.ID]

    public init(id: LockID, name: String?, isHeld: Bool, mode: Mode?, holders: [AgentTask.ID]) {
        self.id = id
        self.name = name
        self.isHeld = isHeld
        self.mode = mode
        self.holders = holders
    }

    public var displayName: String { name ?? "unnamed resource \(id.digest.prefix(8))" }

    /// The readable start of a resource name, without the paths, digests, and device identifiers
    /// that adapters append: `example:cache:/Users/…` becomes `example:cache`.
    public var shortName: String {
        guard let name else { return displayName }
        let words = name.split(separator: ":").prefix { part in
            part.utf8.count <= 24 && part.contains(where: \.isLetter)
                && part.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        }
        return words.isEmpty ? name : words.joined(separator: ":")
    }
}
