@testable import AgentBuildViewer
import Darwin
import Foundation
import LeaseActivity
import Testing

struct TaskTextTests {
    private let compile = lease("host:compile"), cache = lease("example:cache:/Users/me/Example")

    @Test func theSpokenDescriptionSaysWhyATaskWaits() {
        let build = task(1, "Example build", [compile]), tests = task(2, "Tests", [compile], project: Project(name: "Example", worktree: "fonts"))
        func spoken(_ holders: AgentTask...) -> String {
            let waiting = task(3, "Waiting", [awaited(compile, holders.map(\.id))])
            return Activity(tasks: holders + [waiting]).spokenDescription(of: waiting)
        }
        #expect(spoken(build) == "Waiting, Queued, waiting for host:compile, held by Example build")
        #expect(spoken(build, tests) == "Waiting, Queued, waiting for host:compile, held by Example build and Tests (Example, fonts)")
        #expect(spoken() == "Waiting, Queued, waiting for host:compile")
    }

    @Test func theSpokenDescriptionNamesEveryLeaseInUse() {
        let unnamed = Lease(id: LockID(registry: "/registry", digest: "0123456789"), name: nil, isHeld: true, mode: .shared, holders: [])
        // The caches of two worktrees differ only in the path.
        let build = task(1, "Build", [cache, lease("example:cache:/Users/me/fonts"), unnamed, compile])
        let tests = task(2, "Tests", [awaited(compile, [build.id])])
        #expect(Activity(tasks: [build, tests]).spokenDescription(of: build) == "Build, Executing, using example:cache and host:compile, 1 waiting")
        let reader = task(3, "Reader", [unnamed])
        #expect(Activity(tasks: [reader]).spokenDescription(of: reader) == "Reader, Executing, using unnamed resource 01234567")
        let ended = task(4, "Build", [compile], hasEnded: true)
        #expect(Activity(tasks: [ended]).spokenDescription(of: ended) == "Build, Ended, host:compile still held by swift")
    }

    @Test(arguments: [
        ("Example build", "Example", nil, nil),
        ("Compile agentbuild", "AgentBuild", nil, nil),
        ("Example build", "Example", "fonts", "fonts"),
        ("swift build", "Sample", nil, "Sample"),
        ("swift build", "Sample", "fonts", "Sample, fonts"),
        // "build" contains "ui", but does not name it.
        ("swift build", "ui", nil, "ui")
    ] as [(String, String, String?, String?)])
    func theOriginAddsOnlyWhatTheTitleDoesNotSay(title: String, project: String, worktree: String?, origin: String?) {
        #expect(task(1, title, [], project: Project(name: project, worktree: worktree)).origin == origin)
    }

    @Test func theSummaryCountsEachPhase() {
        let running = task(1, "Running", [compile]), ended = task(2, "Ended", [cache], hasEnded: true)
        let waiting = task(3, "Waiting", [awaited(compile, [running.id])])
        #expect(Activity(tasks: [waiting, running, ended]).summary == "1 ended, 1 executing, 1 queued")
        #expect(Activity(tasks: [running]).summary == "1 executing")
        #expect(Activity.idle.summary == "No tasks")
    }

    @Test(arguments: [
        (0, "0 sec"), (59.9, "59 sec"), (60, "1 min"), (119.9, "1 min"), (4_379, "72 min"), (9_540, "159 min"), (35_999, "599 min"), (36_000, "10 hr"), (93_780, "26 hr"),
        // The clock can be set back while a task runs.
        (-5, "0 sec")
    ])
    func elapsedTimeNeverClaimsMoreThanHasPassed(seconds: Double, text: String) {
        #expect(ElapsedFormat().format(.seconds(seconds)) == text)
    }

    /// SwiftUI asks for the next change and does not look at the clock before that.
    @Test(arguments: [-5, 0, 0.5, 58.2, 59.9, 60, 61, 3_599.5, 9_540, 35_999.5, 36_000, 40_000])
    func elapsedTimeAnnouncesEveryChange(seconds: Double) throws {
        let format = ElapsedFormat(), now = Duration.seconds(seconds)
        let next = try #require(format.discreteInput(after: now))
        #expect(next > now)
        // Nothing changes until then.
        for step in 0..<100 {
            #expect(format.format(now + (next - now) * step / 100) == format.format(now))
        }
        #expect(seconds < 0 || format.format(next) != format.format(now))
    }

    @Test func registriesOfTestSuitesAreNotWatched() throws {
        let folder = try #require(realpath(NSTemporaryDirectory(), nil))
        defer { free(folder) }
        #expect(!ActivityMonitor.isWatched(registry: String(cString: folder) + "/registry"))
        #expect(!ActivityMonitor.isWatched(registry: "/private/tmp/registry"))
        #expect(ActivityMonitor.isWatched(registry: NSHomeDirectory() + "/.agentlease"))
    }
}
