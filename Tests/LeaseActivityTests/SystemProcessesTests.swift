import Darwin
import Foundation
@testable import LeaseActivity
import Testing

struct SystemProcessesTests {
    @Test func onlySettledSystemProcessesAreSkipped() throws {
        // A program that launchd has just started still looks like this: a new process running a
        // helper from the system volume. Skipping it would hide the program it is about to become.
        let helper = Process()
        let input = Pipe()
        helper.executableURL = URL(filePath: "/usr/libexec/PlistBuddy")
        helper.arguments = [FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path()]
        helper.standardInput = input
        helper.standardOutput = Pipe()
        try helper.run()
        defer { helper.terminate() }

        let all = Set(Kernel.userProcessIDs())
        var systemProcesses = SystemProcesses()
        let examined = Set(systemProcesses.removed(from: all))
        #expect(examined.isSuperset(of: [getpid(), helper.processIdentifier]))
        // Finder, the Dock, and many background agents are always running.
        #expect(examined.count < all.count)
    }
}
