import AgentLeaseCore
import Darwin
import Foundation
@testable import LeaseActivity
import Testing

struct RunRecordIndexTests {
    private let digests: Set<String>
    private let registry: TestRegistry

    init() throws {
        registry = try TestRegistry()
        digests = [try ResourceName("test:a").lockDigest]
    }

    @Test func aRecordFollowsItsRunUntilItFinishes() throws {
        let process = ProcessIdentity(pid: 10, startedAt: .now - 60)
        var index = RunRecordIndex(registry: registry.root)

        try registry.publish(.acquiring, runID: "run", pid: 10, startedAt: .now)
        index.refresh(since: process.startedAt, livePIDs: [10])
        #expect(index.entry(for: process, digests: digests)?.record.state == .acquiring)

        try registry.publish(.running, runID: "run", pid: 10, startedAt: .now)
        index.refresh(since: process.startedAt, livePIDs: [10])
        #expect(index.entry(for: process, digests: digests)?.record.state == .running)

        try registry.publish(.exited, runID: "run", pid: 10, startedAt: .now)
        index.refresh(since: process.startedAt, livePIDs: [10])
        #expect(index.entry(for: process, digests: digests) == nil)
    }

    @Test func aReusedProcessIdentifierDoesNotInheritAnOldRecord() throws {
        // A killed coordinator leaves its record at "acquiring" forever.
        try registry.publish(.acquiring, runID: "abandoned", pid: 10, startedAt: .now - 3_600)
        var index = RunRecordIndex(registry: registry.root)
        index.refresh(since: .distantPast, livePIDs: [10])
        #expect(index.entry(for: ProcessIdentity(pid: 10, startedAt: .now - 60), digests: digests) == nil)
    }

    @Test func aRecordForOtherResourcesDoesNotDescribeTheTask() throws {
        try registry.publish(.running, runID: "unrelated", pid: 10, startedAt: .now, resource: "test:b")
        var index = RunRecordIndex(registry: registry.root)
        index.refresh(since: .distantPast, livePIDs: [10])
        #expect(index.entry(for: ProcessIdentity(pid: 10, startedAt: .now - 60), digests: digests) == nil)
    }
}
