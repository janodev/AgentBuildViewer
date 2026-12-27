import Foundation
@testable import LeaseActivity
import Testing

struct DescriptionTests {
    @Test(arguments: [
        ("agentlease run --resource host:compile -- /usr/bin/swift build -c release", "swift build -c release", "swift build"),
        ("/tools/agentbuild example build --route build", "agentbuild example build --route build", "Example build"),
        ("/tools/agentbuild sample test", "agentbuild sample test", "sample test"),
        ("/usr/bin/git log -- file", "git log -- file", "git log"),
        ("/bin/sleep 20", "sleep 20", "sleep 20")
    ])
    func commandsReadTheWayTheyWereRequested(arguments: String, text: String, title: String) {
        let requested = CommandText.requested(arguments.split(separator: " ").map(String.init))
        #expect(CommandText.text(requested) == text)
        #expect(CommandText.title(requested, label: nil, project: "Example") == title)
    }

    @Test func aLabelIsTheTitleUnlessItIsOnlyThePlaceholder() {
        #expect(CommandText.title(["/usr/bin/swift", "build"], label: "Compile it", project: nil) == "Compile it")
        #expect(CommandText.title(["/usr/bin/swift", "build"], label: "agentbuild command", project: nil) == "swift build")
    }

    /// Running what the viewer shows has to give the program the arguments it was started with.
    @Test func aCommandCanBePastedIntoAShell() throws {
        let home = NSHomeDirectory()
        let arguments = [
            "/bin/echo", home, home + "/", home + "/a file", home + "sick", "two words", "it's", "", "~/literal", "$HOME", "*",
            "--option", home + "/file", "-x"
        ]
        let text = CommandText.text(arguments)
        #expect(text.contains(" \\\n  --option ~/file"))

        let shell = Process(), output = Pipe()
        shell.executableURL = URL(filePath: "/bin/zsh")
        shell.arguments = ["-fc", "echo() { printf '%s\\0' \"$@\" }\n" + text]
        shell.standardOutput = output
        try shell.run()
        let printed = output.fileHandleForReading.readDataToEndOfFile().split(separator: 0, omittingEmptySubsequences: false)
        #expect(printed.dropLast().map { String(decoding: $0, as: UTF8.self) } == Array(arguments.dropFirst()))
    }

    @Test(arguments: [
        ("host:compile", "host:compile"),
        ("example:cache:/Users/me/Example/DerivedData", "example:cache"),
        ("build-slot:16777234:8123:slot-6d0460e349a702bee95713a895198f7f", "build-slot"),
        ("device:ios:00008027-000D05610130402E", "device:ios"),
        ("/only/a/path", "/only/a/path")
    ])
    func shortResourceNamesKeepOnlyTheReadableStart(name: String, short: String) {
        let lock = LockID(registry: "/registry", digest: "digest")
        #expect(Lease(id: lock, name: name, isHeld: true, mode: nil, holders: []).shortName == short)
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
