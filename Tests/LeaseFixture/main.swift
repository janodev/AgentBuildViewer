import AgentLeaseCore
import Darwin
import Foundation

// Takes leases the way AgentBuild does, and holds them until standard input closes.
//
// Usage: LeaseFixture <registry> <label> [--high] [--holding <registry>] [--record] [--with-child] [--zero-wait <count>] [+exclusive | -shared]...

var arguments = Array(CommandLine.arguments.dropFirst())
let registry = arguments.removeFirst()
let label = arguments.removeFirst()
let high = arguments.first == "--high"
if high { arguments.removeFirst() }
var outerRoot: String?
if arguments.first == "--holding" {
    arguments.removeFirst()
    outerRoot = arguments.removeFirst()
}
let publishesRecord = arguments.first == "--record"
if publishesRecord { arguments.removeFirst() }
let startsChild = arguments.first == "--with-child"
if startsChild { arguments.removeFirst() }
var attempts = 0
if arguments.first == "--zero-wait" {
    attempts = Int(arguments[1])!
    arguments.removeFirst(2)
}

let paths = try AgentLeasePaths.open(selectedRoot: registry)
let resources = try ResourceSet(
    exclusive: arguments.filter { $0.hasPrefix("+") }.map { String($0.dropFirst()) },
    shared: arguments.filter { $0.hasPrefix("-") }.map { String($0.dropFirst()) }
)
let runID = UUID().uuidString
let startedAt = RunRecord.timestamp()

func publish(_ state: RunState) throws {
    guard publishesRecord else { return }
    try AtomicJSONStore(paths: paths).replace(RunRecord(
        runID: runID, mode: .run, state: state, resources: resources.resources.map(\.value),
        resourceLeases: resources.leases, label: label, bead: nil, coordinatorPID: getpid(), childPID: nil,
        workingDirectory: FileManager.default.currentDirectoryPath, executable: "/usr/bin/true",
        resolvedExecutable: "/usr/bin/true", argumentCommitment: "", arguments: nil, startedAt: startedAt,
        finishedAt: nil, receivedSignal: nil, termination: nil, failure: nil
    ), named: "\(runID).json")
}

@Sendable func metadata(_ lease: ResourceLease) -> LockMetadata {
    LockMetadata(
        resourceName: lease.resource.value, leaseMode: lease.mode, runID: runID, coordinatorPID: getpid(),
        childPID: nil, mode: .run, state: .acquired, label: label, bead: nil, acquiredAt: startedAt
    )
}

/// Starts a process that owns the lease too, as every compiler of a build does. It reads the same
/// input, so it ends when the test closes it, even if this process was killed before.
func startChild(inheriting lease: LeaseSet) throws {
    try lease.clearCloseOnExec()
    var child: pid_t = 0
    var arguments = [strdup("cat"), nil]
    guard posix_spawn(&child, "/bin/cat", nil, nil, &arguments, environ) == 0 else { throw POSIXError(.ECHILD) }
}

setvbuf(stdout, nil, _IOLBF, 0)

// Exits even while still waiting for a lease, so no test can hang on this process or leave it behind.
Thread.detachNewThread {
    while readLine() != nil {}
    exit(0)
}

if attempts > 0 {
    // Each attempt fails if anything else touches the lock at that instant.
    var failures = 0
    print("ready")
    for _ in 0..<attempts {
        do {
            try await LeaseSet.acquire(resources, paths: paths, waitSeconds: 0, initialMetadata: metadata).release()
        } catch {
            failures += 1
        }
    }
    print("failures \(failures)")
} else {
    var outer: LeaseSet?
    if let outerRoot {
        outer = try await LeaseSet.acquire(
            resources, paths: AgentLeasePaths.open(selectedRoot: outerRoot), waitSeconds: nil, initialMetadata: metadata
        )
    }
    defer { outer?.release() }
    try publish(.acquiring)
    print("ready")
    let lease = try await LeaseSet.acquire(resources, paths: paths, waitSeconds: nil, priority: high ? .high : .normal, initialMetadata: metadata)
    if startsChild { try startChild(inheriting: lease) }
    try publish(.running)
    print("acquired")
    try await Task.sleep(for: .seconds(3_600))
    lease.release()
}
