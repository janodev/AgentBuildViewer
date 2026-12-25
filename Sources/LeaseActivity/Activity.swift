import AgentLeaseCore
import Darwin
import Foundation

/// The tasks coordinated through AgentLease at one moment.
public struct Activity: Equatable, Sendable {
    /// Tasks that own every lease they asked for, longest running first.
    public var executing: [AgentTask]
    /// Tasks waiting for a lease, longest waiting first. AgentLease has no fixed order: when a
    /// lease is released, any waiting task can take it.
    public var queued: [AgentTask]

    public static let idle = Activity(executing: [], queued: [])

    public var isIdle: Bool { executing.isEmpty && queued.isEmpty }

    public init(executing: [AgentTask], queued: [AgentTask]) {
        self.executing = executing
        self.queued = queued
    }

    public func task(_ id: AgentTask.ID?) -> AgentTask? {
        executing.first { $0.id == id } ?? queued.first { $0.id == id }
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

/// A process that takes leases for its own work, such as one `agentbuild` invocation.
public struct AgentTask: Equatable, Identifiable, Sendable {
    public enum Phase: Sendable {
        case executing
        case queued
    }

    public let id: ProcessIdentity
    public let title: String
    public let command: String
    public let directory: String?
    public let project: Project?
    public let phase: Phase
    public let phaseStart: PhaseStart
    public let leases: [Lease]
    public let registry: String
    /// The AgentLease run, for tasks that publish a run record.
    public let runID: String?
    /// The process that took the leases is gone, but one it started still holds them.
    public let coordinatorExited: Bool

    public init(
        id: ProcessIdentity, title: String, command: String, directory: String?, project: Project?,
        phase: Phase, phaseStart: PhaseStart, leases: [Lease], registry: String, runID: String?,
        coordinatorExited: Bool
    ) {
        self.id = id
        self.title = title
        self.command = command
        self.directory = directory
        self.project = project
        self.phase = phase
        self.phaseStart = phaseStart
        self.leases = leases
        self.registry = registry
        self.runID = runID
        self.coordinatorExited = coordinatorExited
    }

    /// The lease that keeps a queued task waiting. AgentLease acquires in name order, so among
    /// several contended leases it is the first.
    public var blockingLease: Lease? {
        let waiting = leases.filter { !$0.isHeld }
        return waiting.first { !$0.holders.isEmpty } ?? waiting.first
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

    /// The SHA-256 digest that names the resource's lock file.
    public let id: String
    /// Nil when only shared owners have used the resource, since they do not record its name.
    public let name: String?
    public let isHeld: Bool
    /// The mode in which the resource is held right now, by this task or by others.
    public let mode: Mode?
    /// Titles of the other tasks that hold the resource.
    public let holders: [String]

    public init(id: String, name: String?, isHeld: Bool, mode: Mode?, holders: [String]) {
        self.id = id
        self.name = name
        self.isHeld = isHeld
        self.mode = mode
        self.holders = holders
    }

    public var displayName: String { name ?? "unnamed resource \(id.prefix(8))" }

    /// The readable start of a resource name, without the paths, digests, and device identifiers
    /// that adapters append: `abdiff:cache:/Users/…` becomes `abdiff:cache`.
    public var shortName: String {
        guard let name else { return displayName }
        let words = name.split(separator: ":").prefix { part in
            part.utf8.count <= 24 && part.contains(where: \.isLetter)
                && part.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        }
        return words.isEmpty ? name : words.joined(separator: ":")
    }
}
