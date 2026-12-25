import AgentLeaseCore
import Darwin
import Foundation
@testable import LeaseActivity
import Testing

/// These run against real leases held by other processes, because the observer rests on kernel
/// behavior that a stand-in would only assume.
struct ActivityObserverTests {
    private let observer = ActivityObserver()
    private let registry: TestRegistry

    init() throws {
        registry = try TestRegistry()
    }

    @Test func anAdapterThatPublishesNoRecordIsQueuedBehindTheTaskHoldingItsLease() async throws {
        let first = try LeaseFixture(registry, "First", "+test:a")
        _ = try await first.line("acquired")
        let second = try LeaseFixture(registry, "Second", "+test:a")

        let waiting = try await observer.observe(registry) { $0.queued.count == 1 }
        #expect(waiting.executing.map(\.title) == ["First"])
        #expect(waiting.queued.first?.blockingLease?.name == "test:a")
        #expect(waiting.queued.first?.blockingLease?.holders == ["First"])

        first.release()
        _ = try await second.line("acquired")
        let promoted = try await observer.observe(registry) { $0.queued.isEmpty && $0.executing.count == 1 }
        #expect(promoted.executing.map(\.title) == ["Second"])
        #expect(promoted.executing.first?.id == waiting.queued.first?.id)
    }

    @Test func aRunRecordNamesAQueuedTaskAndSaysHowLongItHasWaited() async throws {
        let holder = try LeaseFixture(registry, "Holder", "--record", "+test:a")
        _ = try await holder.line("acquired")
        let waiter = try LeaseFixture(registry, "Waiter", "--record", "+test:a")
        _ = try await waiter.line("ready")
        let ready = Date()
        try await Task.sleep(for: .milliseconds(200))

        // The viewer starts late, and still knows that the wait began earlier.
        let task = try #require(try await observer.observe(registry) { $0.queued.count == 1 }.queued.first)
        #expect(task.title == "Waiter")
        #expect(task.runID != nil)
        #expect(task.phaseStart.isExact)
        #expect(task.phaseStart.date <= ready)
    }

    @Test func sharedOwnersExecuteTogetherAndBlockAnExclusiveTask() async throws {
        let owners = try ["One", "Two"].map { try LeaseFixture(registry, $0, "--record", "-test:a") }
        for owner in owners { _ = try await owner.line("acquired") }
        let exclusive = try LeaseFixture(registry, "Exclusive", "+test:a")
        _ = try await exclusive.line("ready")

        let activity = try await observer.observe(registry) { $0.executing.count == 2 && $0.queued.count == 1 }
        #expect(Set(activity.executing.map(\.title)) == ["One", "Two"])
        #expect(activity.queued.first?.blockingLease?.holders == ["One", "Two"])
        #expect(activity.queued.first?.blockingLease?.mode == .shared)
    }

    @Test func aKilledTaskWhoseChildKeepsTheLeaseIsStillReported() async throws {
        let build = try LeaseFixture(registry, "Build", "--with-child", "+test:a")
        _ = try await build.line("acquired")
        // The child holds the lease as well, but it is part of the same task.
        let running = try await observer.observe(registry) { !$0.isIdle }
        #expect(running.executing.map(\.id.pid) == [build.pid])
        #expect(running.executing.first?.coordinatorExited == false)

        build.kill()
        let orphaned = try await observer.observe(registry) { $0.executing.first.map { $0.id.pid != build.pid } ?? false }
        #expect(orphaned.executing.map(\.title) == ["Build"])
        #expect(orphaned.executing.first?.coordinatorExited == true)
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
