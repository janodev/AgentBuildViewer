import AgentLeaseCore
import Darwin
import Foundation
@testable import LeaseActivity
import Testing

struct ClaimsTests {
    private let compile = LockID(registry: "/registry", digest: "compile")
    private let cache = LockID(registry: "/registry", digest: "cache")

    @Test func compilersBelongToTheBuildThatStartedThem() {
        // The worker (11) does not hold the lease itself, which must not split the build in two.
        let claims = attribute(
            held: [compile: [10, 12, 13, 14]], mode: .exclusive, parents: [10: 1, 11: 10, 12: 11, 13: 12, 14: 12]
        )
        #expect(claims == [10: Claim(held: [compile])])
    }

    @Test func aBuildCanHoldOneLeaseWhileWaitingForAnother() {
        let claims = attribute(
            held: [cache: [10], compile: [20]], waiting: [compile: [10]], mode: .exclusive, parents: [10: 1, 20: 1]
        )
        #expect(claims == [10: Claim(held: [cache], waiting: [compile]), 20: Claim(held: [compile])])
    }

    @Test func independentSharedOwnersAreSeparateTasks() {
        let claims = attribute(held: [compile: [10, 20]], mode: .shared, parents: [10: 1, 20: 1])
        #expect(Set(claims.keys) == [10, 20])
    }

    @Test func survivorsOfADeadCoordinatorAreOneTask() {
        let claims = attribute(held: [compile: [31, 30]], mode: .exclusive, parents: [30: 1, 31: 1])
        #expect(claims == [30: Claim(held: [compile])])
    }

    @Test func aNestedBuildOwnsOnlyTheLeaseItAskedFor() {
        // 12 inherits the outer lease from 10.
        let claims = attribute(
            held: [cache: [10, 12]], waiting: [compile: [12]], mode: .exclusive, parents: [10: 1, 11: 10, 12: 11]
        )
        #expect(claims == [10: Claim(held: [cache]), 12: Claim(waiting: [compile])])
    }

    @Test func aBuildWaitingForItsOwnAncestorIsQueued() {
        // This is a deadlock, and the viewer has to show it rather than count 11 as an owner.
        let claims = attribute(
            held: [compile: [10, 11]], waiting: [compile: [11]], mode: .exclusive, parents: [10: 1, 11: 10]
        )
        #expect(claims == [10: Claim(held: [compile]), 11: Claim(waiting: [compile])])
    }

    private func attribute(
        held: [LockID: [pid_t]], waiting: [LockID: [pid_t]] = [:], mode: LeaseMode, parents: [pid_t: pid_t]
    ) -> [pid_t: Claim] {
        let references = held.flatMap { lock, pids in pids.map { LockReference(pid: $0, lock: lock, isHeld: true) } }
            + waiting.flatMap { lock, pids in pids.map { LockReference(pid: $0, lock: lock, isHeld: false) } }
        return Claims.attribute(
            Set(references),
            locks: held.mapValues { _ in LockObservation(mode: mode, metadata: nil, modified: .now) },
            processes: parents.reduce(into: [:]) { nodes, entry in
                let startedAt = Date(timeIntervalSince1970: Double(entry.key))
                nodes[entry.key] = ProcessNode(
                    identity: ProcessIdentity(pid: entry.key, startedAt: startedAt), parent: entry.value
                )
            }
        )
    }
}
