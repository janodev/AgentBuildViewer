import AgentLeaseCore
import Darwin
import Dispatch
import Foundation
@testable import LeaseActivity
import Testing

/// A private AgentLease registry that is deleted with the test.
final class TestRegistry: Sendable {
    let paths: AgentLeasePaths
    var root: String { paths.rootPath }

    init() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "registry-\(UUID().uuidString)")
        paths = try AgentLeasePaths.open(selectedRoot: folder.path(percentEncoded: false))
    }

    deinit {
        try? FileManager.default.removeItem(atPath: root)
    }

    func publish(_ state: RunState, runID: String, pid: pid_t, startedAt: Date, resource: String = "test:a") throws {
        let timestamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(startedAt)
        try AtomicJSONStore(paths: paths).replace(RunRecord(
            runID: runID, mode: .run, state: state, resources: [resource], label: runID, bead: nil, coordinatorPID: pid,
            childPID: nil, workingDirectory: "/", executable: "/usr/bin/true", resolvedExecutable: "/usr/bin/true",
            argumentCommitment: "", arguments: nil, startedAt: timestamp, finishedAt: nil, receivedSignal: nil,
            termination: nil, failure: nil
        ), named: "\(runID).json")
    }

    /// Returns the path of the record.
    func publishWait(pid: pid_t, startedAt: Date, resource: String = "test:a") throws -> String {
        let folder = root + "/" + WaitRecord.directoryName
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let path = "\(folder)/\(UUID().uuidString).json"
        let record = WaitRecord(
            coordinatorPID: pid,
            resourceLeases: try ResourceSet(exclusive: [resource], shared: []).leases,
            startedAt: Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(startedAt)
        )
        try JSONEncoder().encode(record).write(to: URL(filePath: path), options: .atomic)
        return path
    }
}

/// A separate process that takes real leases and keeps them until it is released.
final class LeaseFixture {
    private let process = Process()
    private let exited = DispatchSemaphore(value: 0)
    private let input = Pipe()
    private var lines: AsyncLineSequence<FileHandle.AsyncBytes>.AsyncIterator
    var pid: pid_t { process.processIdentifier }

    init(_ registry: TestRegistry, _ label: String, _ arguments: String...) throws {
        let output = Pipe()
        lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        process.executableURL = Bundle(for: LeaseFixture.self).bundleURL
            .deletingLastPathComponent().appending(path: "LeaseFixture")
        process.arguments = [registry.root, label] + arguments
        process.standardInput = input
        process.standardOutput = output
        // Register before launch so even a fast exit wakes teardown. Pumping a
        // worker thread's run loop in waitUntilExit can miss that notification.
        process.terminationHandler = { [exited] _ in exited.signal() }
        try process.run()
    }

    deinit {
        release()
        if exited.wait(timeout: .now() + 5) == .timedOut {
            Issue.record("Lease fixture \(pid) did not finish after stdin closed")
        }
    }

    /// Waits for the fixture to print a line that starts with `prefix`.
    func line(_ prefix: String) async throws -> String {
        while let line = try await lines.next() {
            if line.hasPrefix(prefix) { return line }
        }
        throw FixtureError.exited(waitingFor: prefix)
    }

    /// Closing the input ends the fixture, which releases its leases.
    func release() {
        try? input.fileHandleForWriting.close()
    }

    /// Ends the fixture without a chance to clean up.
    func kill() {
        Darwin.kill(pid, SIGKILL)
    }

    enum FixtureError: Error { case exited(waitingFor: String) }
}

extension ActivityObserver {
    /// Observes until `condition` holds, since a fixture needs a moment to reach its next state.
    func observe(
        until condition: (Activity) -> Bool, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> Activity {
        let deadline = ContinuousClock.now + .seconds(15)
        while ContinuousClock.now < deadline {
            let activity = observe()
            if condition(activity) { return activity }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("The expected state was not observed within 15 seconds", sourceLocation: sourceLocation)
        return observe()
    }
}
