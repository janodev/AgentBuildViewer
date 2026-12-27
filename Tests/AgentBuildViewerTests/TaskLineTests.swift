@testable import AgentBuildViewer
import AgentLeaseCore
import Foundation
import LeaseActivity
import Testing

struct TaskLineTests {
    private let compile = lease("host:compile"), test = lease("host:test", mode: .shared)
    private let cache = lease("example:cache:/Users/me/Example"), graph = lease("example:graph:/Users/me/Example", mode: .shared)

    @Test func queueOrderWinsWhenTwoHoldersHaveDifferentPrioritiesBehindThem() throws {
        func wait(_ priority: String, promoted: Bool = false) throws -> WaitRecord {
            let json = #"""
            {"schemaVersion":2,"coordinatorPID":1,"resourceLeases":[],"priority":"\#(priority)",
             "ticket":1,"startedAt":"","isPromoted":\#(promoted)}
            """#
            return try JSONDecoder().decode(WaitRecord.self, from: Data(json.utf8))
        }
        let build = task(1, "Compile", [compile])
        let tests = task(2, "Tests", [test])
        let first = task(3, "First", [awaited(compile, [build.id])], wait: try wait("normal"))
        let high = task(4, "Important", [awaited(test, [tests.id])], wait: try wait("high"))
        let activity = Activity(tasks: [build, tests, first, high])
        #expect(activity.lines.map(\.task.title) == ["Compile", "Tests", "Important", "First"])
        #expect(activity.lines.last?.note == "behind Compile")
        #expect(activity.spokenDescription(of: high).contains("high priority"))

        let next = task(5, "Chosen", [awaited(compile, [build.id])], wait: try wait("normal", promoted: true))
        let promoted = Activity(tasks: [build, tests, first, high, next])
        #expect(promoted.lines.map(\.task.title) == ["Compile", "Tests", "Chosen", "Important", "First"])
        #expect(promoted.spokenDescription(of: next).contains("Run Next"))
        #expect(first.promotionTarget == nil)
    }

    @Test func aTaskHangsFromTheOneInItsWay() {
        let build = task(1, "Build", [compile, graph]), tests = task(2, "Tests", [test])
        // This one waits and is in the way at the same time.
        let writer = task(3, "Writer", [cache, awaited(graph, [build.id])])
        let reader = task(4, "Reader", [awaited(cache, [writer.id])]), other = task(5, "Other", [awaited(compile, [build.id])])
        let released = task(6, "Released", [awaited(compile, [])]), ended = task(7, "Ended", [lease("host:ui")], hasEnded: true)
        let lines = Activity(tasks: [released, build, writer, tests, reader, other, ended]).lines
        #expect(lines.map(\.task.title) == ["Ended", "Build", "Writer", "Reader", "Other", "Tests", "Released"])
        #expect(lines.map(\.nesting) == [[], [], [true], [true, false], [false], [], []])
        #expect(lines.map(\.isBlocking) == [false, true, true, false, false, false, false])
        #expect(Activity.idle.lines.isEmpty)
    }

    @Test func aLineLeavesOutTheLeaseOfTheOneItHangsFrom() {
        let build = task(1, "Build", [graph, compile]), first = task(2, "First", [awaited(compile, [build.id])])
        #expect(Activity(tasks: [build, first]).lines.map(\.lease) == ["host:compile", nil])
        // A line names one lease. A task that waits for another one of the same build says so.
        let second = task(3, "Second", [awaited(graph, [build.id])])
        #expect(Activity(tasks: [build, first, second]).lines.map(\.lease) == ["host:compile", nil, "example:graph"])
    }

    @Test func aTaskNamesTheLeaseThatOthersWantOrCouldWant() {
        let build = task(1, "Build", [graph, cache, compile])
        #expect(Activity(tasks: [build]).lines[0].lease == "host:compile")
        #expect(Activity(tasks: [build, task(2, "Writer", [awaited(graph, [build.id])])]).lines[0].lease == "example:graph")
        #expect(Activity(tasks: [task(3, "Build", [graph, cache])]).lines[0].lease == "example:cache")
        #expect(Activity(tasks: [task(4, "Reader", [graph])]).lines[0].lease == "example:graph")
    }

    @Test func aTaskBehindSeveralHangsFromTheFirstAndCountsTheRest() {
        let first = task(1, "First", [test]), second = task(2, "Second", [test]), third = task(3, "Third", [test])
        func lines(_ holders: AgentTask...) -> [TaskLine] {
            // The kernel lists the holders in any order.
            Activity(tasks: holders + [task(4, "Performance tests", [awaited(test, holders.reversed().map(\.id))])]).lines
        }
        #expect(lines(first).map(\.note) == [nil, nil])
        #expect(lines(first, second, third).map(\.task.title) == ["First", "Performance tests", "Second", "Third"])
        #expect(lines(first, second, third).map(\.note) == [nil, "+2 more", nil, nil])
        // One that waits itself has been there longer, but it is not what keeps the others waiting.
        let paused = task(5, "Paused", [test, awaited(compile, [])])
        #expect(lines(paused, first).map(\.task.title) == ["First", "Performance tests", "Paused"])
    }

    @Test func aLineExplainsWhatItsPlaceDoesNot() {
        let ended = task(1, "Build", [compile, awaited(cache, [])], hasEnded: true)
        #expect(Activity(tasks: [ended]).lines.map(\.note) == ["1 swift"])
        #expect(Activity(tasks: [ended]).lines.map(\.lease) == ["host:compile"])
        let hidden = Lease(id: compile.id, name: compile.name, isHeld: false, mode: .exclusive, holders: [])
        #expect(Activity(tasks: [task(2, "Tests", [hidden])]).lines.map(\.note) == ["holder unknown"])
        #expect(Activity(tasks: [task(3, "Tests", [awaited(compile, [])])]).lines.map(\.note) == [nil])
    }

    @Test func tasksThatWaitForEachOtherAreListed() {
        let first = identity(1), second = identity(2)
        let lines = Activity(tasks: [
            task(1, "First", [cache, awaited(graph, [second])]), task(2, "Second", [graph, awaited(cache, [first])])
        ]).lines
        #expect(lines.map(\.task.title) == ["First", "Second"])
        #expect(lines.map(\.note) == ["behind Second", nil])
    }
}
