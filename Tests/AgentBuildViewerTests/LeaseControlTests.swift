@testable import AgentBuildViewer
import AgentLeaseCore
import Foundation
import LeaseActivity
import Testing

@MainActor
struct LeaseControlTests {
    @Test func runNextUsesTheWaitRegistryOnceAndIgnoresAStaleClick() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: home) }
        let paths = try AgentLeasePaths.open(selectedRoot: home.appending(path: "project").path)
        let host = home.appending(path: "host").path
        let holder = try FileLock(resource: ResourceName("test:slot"), paths: paths)
        try #require(try holder.tryAcquire())
        defer { holder.release() }
        var environment = ProcessInfo.processInfo.environment
        environment[ChildEnvironment.heldResourcesKey] = nil
        environment["AGENTLEASE_COMPILE_HOME"] = host
        environment[AgentLeasePaths.homeEnvironmentKey] = paths.rootPath
        let next = try AgentLeasePaths.open(selectedRoot: home.appending(path: "next").path)
        let another = try FileLock(resource: ResourceName("test:slot"), paths: next)
        try #require(try another.tryAcquire())
        defer { another.release() }
        let observer = ActivityObserver { [first = paths.rootPath, second = next.rootPath] in $0 == first || $0 == second }
        // Both waits belong to the same process, label and resource name.
        let waiter = Process()
        let input = Pipe()
        waiter.executableURL = Bundle(for: BundleAnchor.self).bundleURL.deletingLastPathComponent().appending(path: "LeaseFixture")
        waiter.arguments = [next.rootPath, "Example", "--holding", paths.rootPath, "+test:slot"]
        waiter.standardInput = input
        waiter.standardOutput = FileHandle.nullDevice
        waiter.environment = environment
        try waiter.run()
        defer { try? input.fileHandleForWriting.close() }

        func waitForLine(in registry: String) async throws -> TaskLine {
            let deadline = ContinuousClock.now + .seconds(5)
            while waiter.isRunning, ContinuousClock.now < deadline {
                let activity = await observer.observe()
                if let line = activity.lines.first(where: { $0.task.pid == waiter.processIdentifier }),
                   line.task.promotionTarget?.registry == registry { return line }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw CocoaError(.fileReadNoSuchFile)
        }

        // Count launches while delegating the complete command to the real CLI.
        let log = home.appending(path: "commands")
        let wrapper = home.appending(path: "agentlease")
        try """
        #!/bin/sh
        echo "$AGENTLEASE_HOME $*" >> "$COMMAND_LOG"
        PATH="$ORIGINAL_PATH" exec agentlease "$@"
        """.write(to: wrapper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapper.path)
        var controlled = environment
        controlled["ORIGINAL_PATH"] = environment["PATH"]
        controlled["PATH"] = home.path
        controlled["COMMAND_LOG"] = log.path
        controlled[AgentLeasePaths.homeEnvironmentKey] = host
        let control = LeaseControl(environment: controlled)
        let first = try await waitForLine(in: paths.rootPath)
        let target = try #require(first.task.promotionTarget)
        #expect(target.registry == paths.rootPath)
        #expect(target.registry != control.root)
        for _ in 0..<50 { control.promote(target) }
        #expect(control.promoting == [target])
        #expect(!control.pending)
        let end = ContinuousClock.now + .seconds(5)
        while !control.promoting.isEmpty {
            try #require(ContinuousClock.now < end)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(control.error == nil)
        let promoted = try #require(await observer.observe().lines.first { $0.task.pid == waiter.processIdentifier })
        #expect(promoted.task.isPromoted)
        #expect(promoted.menuID == first.menuID)
        control.promote(target)
        #expect(control.promoting.isEmpty)
        holder.release()
        let later = try await waitForLine(in: next.rootPath)
        let laterTarget = try #require(later.task.promotionTarget)
        #expect(later.id == first.id)
        #expect(later.menuID != first.menuID)
        #expect(later.task.phaseStart.date > first.task.phaseStart.date)
        #expect(laterTarget != target)
        control.promote(target)
        #expect(control.promoting.isEmpty)
        #expect(await observer.observe().queued.first?.promotionTarget == laterTarget)
        #expect(try String(contentsOf: log, encoding: .utf8) == "\(paths.rootPath) promote \(target.waitID.uuidString)\n")
        #expect(!FileManager.default.fileExists(atPath: host))
        try input.fileHandleForWriting.close()
        let deadline = ContinuousClock.now + .seconds(5)
        while waiter.isRunning {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(waiter.terminationStatus == 0)
    }

    @Test func repeatedClicksShareOneCommandAndStaleActionsAreIgnored() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        var environment = ProcessInfo.processInfo.environment
        environment[ChildEnvironment.heldResourcesKey] = nil
        environment["AGENTLEASE_COMPILE_HOME"] = home.path
        environment[AgentLeasePaths.homeEnvironmentKey] = home.path
        let control = LeaseControl(environment: environment)
        defer {
            if PauseSession.activeID(stateRoot: home.path) != nil {
                let resume = Process()
                resume.executableURL = URL(filePath: "/usr/bin/env")
                resume.arguments = ["agentlease", "resume"]
                resume.environment = environment
                try? resume.run()
                if resume.isRunning { resume.waitUntilExit() }
            }
            try? FileManager.default.removeItem(at: home)
        }
        for _ in 0..<50 { control.togglePause(expected: nil) }
        #expect(control.pending)
        try await settle(control)
        let session = try #require(control.session)
        control.togglePause(expected: nil)
        #expect(!control.pending)
        #expect(PauseSession.activeID(stateRoot: home.path) == session)
        for _ in 0..<50 { control.togglePause(expected: session) }
        try await settle(control)
        #expect(control.session == nil)
        #expect(PauseSession.activeID(stateRoot: home.path) == nil)
    }

    private func settle(_ control: LeaseControl) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while control.pending {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(control.error == nil)
    }
}

private final class BundleAnchor {}
