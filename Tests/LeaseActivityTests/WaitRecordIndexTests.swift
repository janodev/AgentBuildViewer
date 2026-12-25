import AgentLeaseCore
import Darwin
import Foundation
@testable import LeaseActivity
import Testing

struct WaitRecordIndexTests {
    private let digests: Set<String>
    private let process = ProcessIdentity(pid: 10, startedAt: .now - 60)
    private let registry: TestRegistry

    init() throws {
        registry = try TestRegistry()
        digests = [try ResourceName("test:a").lockDigest]
    }

    @Test func aRecordLastsAsLongAsTheWait() throws {
        var index = WaitRecordIndex(registry: registry.root)
        index.refresh()
        #expect(index.start(for: process, digests: digests) == nil)

        let path = try registry.publishWait(pid: 10, startedAt: .now - 30)
        index.refresh()
        let start = try #require(index.start(for: process, digests: digests))
        #expect(abs(start.timeIntervalSinceNow + 30) < 5)
        #expect(index.resourceNames == ["test:a"])

        try FileManager.default.removeItem(atPath: path)
        index.refresh()
        #expect(index.start(for: process, digests: digests) == nil)
    }

    @Test func leftoversAndOtherWaitsDoNotDescribeTheTask() throws {
        // A killed process leaves its record behind, and its identifier can be used again.
        _ = try registry.publishWait(pid: 10, startedAt: .now - 3_600)
        _ = try registry.publishWait(pid: 10, startedAt: .now - 30, resource: "test:b")
        _ = try registry.publishWait(pid: 11, startedAt: .now - 30)
        var index = WaitRecordIndex(registry: registry.root)
        index.refresh()
        #expect(index.start(for: process, digests: digests) == nil)
    }

    @Test func anUnreadableRecordIsIgnored() throws {
        let path = try registry.publishWait(pid: 10, startedAt: .now - 30)
        try Data("{".utf8).write(to: URL(filePath: path).deletingLastPathComponent().appending(path: "broken.json"))
        var index = WaitRecordIndex(registry: registry.root)
        index.refresh()
        #expect(index.start(for: process, digests: digests) != nil)
    }
}
