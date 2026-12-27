import AgentLeaseCore
import Darwin
import Foundation
@testable import LeaseActivity
import Testing

/// These run against real leases held by other processes, because the observer rests on kernel
/// behavior that a stand-in would only assume.
struct ActivityObserverTests {
    private let observer: ActivityObserver
    private let registry: TestRegistry

    init() throws {
        registry = try TestRegistry()
        // Other builds may be running on this Mac at the same time.
        observer = ActivityObserver { [root = registry.root] in $0 == root }
    }

    @Test func aSharedReaderThatGivesWayDoesNotBlameACompatibleReader() async throws {
        let reader = try LeaseFixture(registry, "Reader", "-host:test")
        _ = try await reader.line("acquired")
        let writer = try LeaseFixture(registry, "Writer", "--high", "+host:test")
        _ = try await observer.observe { $0.queued.first?.isHighPriority == true }
        let peer = try LeaseFixture(registry, "Peer", "-host:test")
        _ = try await peer.line("ready")
        let activity = try await observer.observe { $0.queued.compactMap(\.wait).count == 2 }
        #expect(activity.queued.map(\.title) == ["Writer", "Peer"])
        #expect(activity.queued.first?.blockingLease?.holders.count == 1)
        #expect(activity.queued.last?.blockingLease?.holders.isEmpty == true)
        reader.release()
        _ = try await writer.line("acquired")
        writer.release()
        _ = try await peer.line("acquired")
    }

    @Test func aStoppedWaiterKeepsItsTicketButOthersCanPassIt() async throws {
        let holder = try LeaseFixture(registry, "Holder", "+test:a")
        _ = try await holder.line("acquired")
        let high = try LeaseFixture(registry, "Important", "--high", "+test:a")
        _ = try await observer.observe { $0.queued.first?.isHighPriority == true }
        let peer = try LeaseFixture(registry, "Peer", "+test:a")
        defer {
            _ = Darwin.kill(high.pid, SIGCONT)
            holder.release()
            high.release()
            peer.release()
        }
        let initial = try await observer.observe { $0.queued.compactMap(\.wait).count == 2 }
        let ticket = try #require(initial.queued.first?.wait?.ticket)
        #expect(initial.queued.map(\.title) == ["Important", "Peer"])
        try #require(Darwin.kill(high.pid, SIGSTOP) == 0)
        let stopped = try await observer.observe { $0.queued.first?.title == "Peer" }
        #expect(stopped.queued.map(\.title) == ["Peer", "Important"])
        #expect(stopped.queued.last?.isHighPriority == true)
        #expect(stopped.queued.last?.isStopped == true)
        #expect(stopped.queued.last?.promotionTarget == nil)
        try #require(Darwin.kill(high.pid, SIGCONT) == 0)
        let continued = try await observer.observe { $0.queued.first?.title == "Important" }
        #expect(continued.queued.first?.wait?.ticket == ticket)
        #expect(continued.queued.first?.isStopped == false)
        #expect(continued.queued.first?.promotionTarget != nil)
    }

    @Test func runNextReordersALiveWaitAndPredictsTheNextOwner() async throws {
        let holder = try LeaseFixture(registry, "Holder", "+test:a")
        _ = try await holder.line("acquired")
        let high = try LeaseFixture(registry, "High", "--high", "+test:a")
        _ = try await observer.observe { $0.queued.first?.isHighPriority == true }
        let project = try TestRegistry()
        defer { withExtendedLifetime(project) {} }
        let both = ActivityObserver { [host = registry.root, slot = project.root] in $0 == host || $0 == slot }
        // Identical resource names and digests, in two unrelated registries.
        let ordinary = try LeaseFixture(registry, "Ordinary", "--holding", project.root, "+test:a")
        let initial = try await both.observe { $0.queued.compactMap(\.wait).count == 2 }
        #expect(initial.queued.map(\.title) == ["High", "Ordinary"])
        let task = try #require(initial.queued.last)
        let target = try #require(task.promotionTarget)
        #expect(initial.executing.first?.promotionTarget == nil)
        #expect(task.leases.first(where: \.isHeld)?.id.registry == project.root)
        #expect(task.blockingLease?.id.registry == registry.root)
        #expect(target.registry == registry.root)
        #expect(target.waitID.uuidString == task.wait?.id)

        let promote = Process()
        promote.executableURL = URL(filePath: "/usr/bin/env")
        promote.arguments = ["agentlease", "promote", target.waitID.uuidString]
        var environment = ProcessInfo.processInfo.environment
        environment[ChildEnvironment.heldResourcesKey] = nil
        environment[AgentLeasePaths.homeEnvironmentKey] = target.registry
        promote.environment = environment
        try promote.run()
        defer { if promote.isRunning { promote.terminate() } }
        let deadline = ContinuousClock.now + .seconds(5)
        while promote.isRunning {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(promote.terminationStatus == 0)
        let changed = try await both.observe { $0.queued.first?.isPromoted == true }
        #expect(changed.queued.first?.id == task.id)
        #expect(changed.queued.first?.promotionTarget == nil)
        #expect(changed.queued.map(\.title) == ["Ordinary", "High"])
        #expect(changed.queued.first?.wait?.ticket == task.wait?.ticket)
        #expect(changed.queued.first?.phaseStart == task.phaseStart)
        holder.release()
        let next = try await observer.observe { $0.executing.first?.pid != holder.pid && !$0.executing.isEmpty }
        try #require(next.executing.first?.pid == ordinary.pid)
        ordinary.release()
        _ = try await high.line("acquired")
    }

    @Test func rankComesFromTheLockedWaitRecordAndMatchesTheNextOwner() async throws {
        let holder = try LeaseFixture(registry, "Holder", "+test:a")
        _ = try await holder.line("acquired")
        let first = try LeaseFixture(registry, "First", "+test:a")
        _ = try await observer.observe { $0.queued.first?.wait != nil }
        let second = try LeaseFixture(registry, "Second", "+test:a")
        _ = try await observer.observe { $0.queued.compactMap(\.wait).count == 2 }
        let high = try LeaseFixture(registry, "Important", "--high", "+test:a")
        let activity = try await observer.observe { $0.queued.first?.isHighPriority == true }
        #expect(activity.queued.map(\.title) == ["Important", "First", "Second"])
        holder.release()
        _ = try await high.line("acquired")
        high.release()
        _ = try await first.line("acquired")
        first.release()
        _ = try await second.line("acquired")
    }

    @Test func pauseIsDistinguishedFromAnOrdinaryLabelWhileDrainingAndHolding() async throws {
        let holder = try LeaseFixture(registry, "Pause", "+host:compile")
        _ = try await holder.line("acquired")
        let initial = try await observer.observe { $0.executing.count == 1 }
        #expect(initial.pause == nil)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["agentlease", "pause"]
        var environment = ProcessInfo.processInfo.environment
        environment[ChildEnvironment.heldResourcesKey] = nil
        environment[AgentLeasePaths.homeEnvironmentKey] = registry.root
        process.environment = environment
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        let draining = try await observer.observe { $0.pause?.phase == .queued }
        #expect(draining.pause?.title == "Pausing")
        #expect(draining.pause?.isHighPriority == false)
        #expect(draining.pause?.promotionTarget == nil)
        let other = ActivityObserver(controlRoot: registry.root + "/other") { [root = registry.root] in $0 == root }
        let elsewhere = try await other.observe { $0.queued.first?.title == "Pausing (other registry)" }
        #expect(elsewhere.queued.first?.promotionTarget == nil)
        holder.release()
        let quiet = try await observer.observe { $0.pause?.phase == .executing }
        #expect(quiet.pause?.title == "Paused")
        let foreign = try await other.observe { $0.executing.first?.title == "Paused (other registry)" }
        #expect(foreign.pause == nil)
        #expect(quiet.pause?.leases.count == LeasePolicy.standard.resources.count)
        process.terminate()
        _ = try await observer.observe { $0.isIdle }
    }

    @Test func anAdapterThatPublishesNoRecordIsQueuedBehindTheTaskHoldingItsLease() async throws {
        let first = try LeaseFixture(registry, "First", "+test:a")
        _ = try await first.line("acquired")
        let second = try LeaseFixture(registry, "Second", "+test:a")

        let waiting = try await observer.observe { $0.queued.count == 1 }
        let holder = try #require(waiting.executing.first)
        #expect(waiting.executing.map(\.title) == ["First"])
        #expect(waiting.queued.first?.blockingLease?.name == "test:a")
        #expect(waiting.queued.first?.blockingLease?.holders == [holder.id])
        #expect(waiting.waiting(for: holder) == waiting.queued)

        first.release()
        _ = try await second.line("acquired")
        let promoted = try await observer.observe { $0.queued.isEmpty && $0.executing.count == 1 }
        #expect(promoted.executing.map(\.title) == ["Second"])
        #expect(promoted.executing.first?.id == waiting.queued.first?.id)
    }

    @Test func aRunRecordNamesAQueuedTaskAndSaysHowLongItHasWaited() async throws {
        let holder = try LeaseFixture(registry, "Holder", "--record", "+test:a")
        _ = try await holder.line("acquired")
        let waiter = try LeaseFixture(registry, "Waiter", "--record", "+test:a")
        _ = try await waiter.line("ready")
        // The helper prints ready before it calls acquire. Wait for publication
        // before taking the upper bound on the actual queue start.
        _ = try await observer.observe { $0.queued.first?.wait != nil }
        let ready = Date()
        try await Task.sleep(for: .milliseconds(200))

        // The viewer starts late, and still knows that the wait began earlier.
        let task = try #require(try await observer.observe { $0.queued.count == 1 }.queued.first)
        #expect(task.title == "Waiter")
        #expect(task.runID != nil)
        #expect(task.phaseStart.isExact)
        #expect(task.phaseStart.date <= ready)
    }

    @Test func aWaitRecordSaysHowLongAnAdapterHasWaited() async throws {
        let holder = try LeaseFixture(registry, "Holder", "+test:b")
        _ = try await holder.line("acquired")
        // It gets the first of its leases, and publishes no run record, as adapters do not.
        let adapter = try LeaseFixture(registry, "Adapter", "+test:a", "+test:b")
        _ = try await adapter.line("ready")
        let waits = registry.root + "/" + WaitRecord.directoryName
        let deadline = ContinuousClock.now + .seconds(15)
        while (try? FileManager.default.contentsOfDirectory(atPath: waits))?.contains(where: { $0.hasSuffix(".json") }) != true {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(5))
        }
        let recorded = Date()
        try await Task.sleep(for: .milliseconds(200))

        // The viewer starts late, and still knows that the wait began earlier.
        let task = try #require(try await observer.observe { $0.queued.count == 1 }.queued.first)
        #expect(task.leases.filter(\.isHeld).map(\.name) == ["test:a"])
        #expect(task.phaseStart.isExact)
        #expect(task.phaseStart.date <= recorded)
    }

    @Test func sharedOwnersExecuteTogetherAndBlockAnExclusiveTask() async throws {
        let owners = try ["One", "Two"].map { try LeaseFixture(registry, $0, "--record", "-test:a") }
        for owner in owners { _ = try await owner.line("acquired") }
        let exclusive = try LeaseFixture(registry, "Exclusive", "+test:a")
        _ = try await exclusive.line("ready")

        let activity = try await observer.observe { $0.executing.count == 2 && $0.queued.count == 1 }
        #expect(Set(activity.executing.map(\.title)) == ["One", "Two"])
        #expect(activity.queued.first?.blockingLease?.holders.count == 2)
        #expect(activity.executing.allSatisfy { activity.waiting(for: $0) == activity.queued })
        #expect(activity.queued.first?.blockingLease?.mode == .shared)
    }

    @Test func aKilledTaskWhoseChildKeepsTheLeaseHasEndedWithoutReleasingIt() async throws {
        let build = try LeaseFixture(registry, "Build", "--with-child", "+test:a")
        _ = try await build.line("acquired")
        // The child holds the lease as well, but it is part of the same task.
        let running = try #require(try await observer.observe { !$0.isIdle }.tasks.first)
        #expect(running.pid == build.pid)

        build.kill()
        let killed = Date()
        // An interrupted build may only need a moment to stop, so nothing is wrong at first.
        let stopping = try #require(try await observer.observe { $0.tasks.first.map { $0.pid != build.pid } ?? true }.tasks.first)
        #expect(stopping.phase == .executing)
        #expect(stopping.phaseStart == running.phaseStart)

        let left = try #require(try await observer.observe { !$0.ended.isEmpty }.tasks.first)
        #expect(left.id == running.id)
        #expect(left.title == "Build")
        #expect(left.pid == stopping.pid)
        #expect(left.executable == "cat")
        #expect(left.phaseStart.isExact)
        #expect(abs(left.phaseStart.date.timeIntervalSince(killed)) < 1)
    }

    @Test func askingWhoHoldsALockNeverMakesAnImmediateAcquisitionFail() async throws {
        // `--wait-seconds 0` fails if the lock is taken for even an instant. Asking in a tight loop
        // would collide with these attempts over and over if asking ever took the lock.
        let impatient = try LeaseFixture(registry, "Impatient", "--zero-wait", "4000", "+test:a")
        _ = try await impatient.line("ready")
        let path = LockID(registry: registry.root, digest: try ResourceName("test:a").lockDigest).path
        let asking = Task.detached {
            var descriptor: Int32 = -1
            while descriptor < 0, !Task.isCancelled { descriptor = open(path, O_RDONLY) }
            defer { close(descriptor) }
            var modes: Set<LeaseMode?> = []
            while !Task.isCancelled { modes.insert(Kernel.lockMode(descriptor: descriptor)) }
            return modes
        }
        let result = try await impatient.line("failures")
        asking.cancel()
        #expect(result == "failures 0")
        // Finding the lock both held and free proves that the questions overlapped the attempts.
        #expect(await asking.value == [.exclusive, nil])
    }
}
