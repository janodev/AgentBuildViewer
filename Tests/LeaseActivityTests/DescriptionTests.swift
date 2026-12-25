import Foundation
@testable import LeaseActivity
import Testing

struct DescriptionTests {
    @Test(arguments: [
        ("agentlease run --resource host:compile -- /usr/bin/swift build -c release", "swift build -c release", "swift build"),
        ("/tools/agentbuild abdiff build --route build", "agentbuild abdiff build --route build", "agentbuild abdiff build"),
        ("/usr/bin/git log -- file", "git log -- file", "git log"),
        ("/bin/sleep 20", "sleep 20", "sleep 20")
    ])
    func commandsReadTheWayTheyWereRequested(arguments: String, line: String, title: String) {
        let requested = CommandText.requested(arguments.split(separator: " ").map(String.init))
        #expect(CommandText.line(requested) == line)
        #expect(CommandText.title(requested) == title)
    }

    @Test func commandLinesQuoteArgumentsAndShortenTheHomeFolder() {
        let arguments = ["/bin/echo", "/Users/me/file", "/Users/meg/file", "two words", "it's", ""]
        #expect(CommandText.line(arguments, home: "/Users/me") == #"echo ~/file /Users/meg/file 'two words' 'it'\''s' ''"#)
    }

    @Test(arguments: [
        ("host:compile", "host:compile"),
        ("abdiff:cache:/Users/me/ABDiff/DerivedData", "abdiff:cache"),
        ("build-slot:16777234:8123:slot-6d0460e349a702bee95713a895198f7f", "build-slot"),
        ("device:ios:00008027-000D05610130402E", "device:ios"),
        ("/only/a/path", "/only/a/path")
    ])
    func shortResourceNamesKeepOnlyTheReadableStart(name: String, short: String) {
        #expect(Lease(id: "digest", name: name, isHeld: true, mode: nil, holders: []).shortName == short)
    }

    @Test func aQueuedTaskIsBlockedByTheFirstContendedLease() {
        // AgentLease opens every lock before acquiring them in order, so a free one can look pending.
        let leases = [
            Lease(id: "1", name: "a:free", isHeld: false, mode: nil, holders: []),
            Lease(id: "2", name: "b:contended", isHeld: false, mode: .exclusive, holders: ["Other"]),
            Lease(id: "3", name: "c:contended", isHeld: false, mode: .exclusive, holders: ["Another"])
        ]
        let task = AgentTask(
            id: ProcessIdentity(pid: 1, startedAt: .now), title: "", command: "", directory: nil, project: nil,
            phase: .queued, phaseStart: PhaseStart(date: .now, isExact: true), leases: leases, registry: "",
            runID: nil, coordinatorExited: false
        )
        #expect(task.blockingLease?.name == "b:contended")
    }

    @Test func processArgumentsStopBeforeTheEnvironment() {
        var count = Int32(2)
        var bytes = withUnsafeBytes(of: &count) { Array($0) }
        bytes += Array("/bin/echo\0\0\0\0echo\0hello\0SECRET=1\0".utf8)
        #expect(Kernel.parseArguments(bytes[...]) == ["echo", "hello"])
    }

    @Test func onlyDigestNamedFilesInALocksFolderAreLeases() {
        let digest = String(repeating: "0a", count: 32)
        #expect(LockID(path: "/registry/locks/\(digest).lock") == LockID(registry: "/registry", digest: digest))
        #expect(LockID(path: "/registry/other/\(digest).lock") == nil)
        #expect(LockID(path: "/registry/locks/\(digest.uppercased()).lock") == nil)
        #expect(LockID(path: "/registry/locks/uv.lock") == nil)
    }
}
