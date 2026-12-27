@testable import AgentBuildViewer
import AgentLeaseCore
import Foundation
import Testing

@MainActor
struct PauseControlTests {
    @Test func repeatedClicksShareOneCommandAndStaleActionsAreIgnored() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        var environment = ProcessInfo.processInfo.environment
        environment[ChildEnvironment.heldResourcesKey] = nil
        environment["AGENTLEASE_COMPILE_HOME"] = home.path
        environment[AgentLeasePaths.homeEnvironmentKey] = home.path
        let control = PauseControl(environment: environment)
        defer {
            if PauseSession.activeID(stateRoot: home.path) != nil {
                let resume = Process()
                resume.executableURL = URL(filePath: "/usr/bin/env")
                resume.arguments = ["agentlease", "resume"]
                resume.environment = environment
                try? resume.run()
                if resume.isRunning { resume.waitUntilExit() }
            }
            try? FileManager.default.removeItem(at: home)
        }
        for _ in 0..<50 { control.perform(expected: nil) }
        #expect(control.pending)
        try await settle(control)
        let session = try #require(control.session)
        control.perform(expected: nil)
        #expect(!control.pending)
        #expect(PauseSession.activeID(stateRoot: home.path) == session)
        for _ in 0..<50 { control.perform(expected: session) }
        try await settle(control)
        #expect(control.session == nil)
        #expect(PauseSession.activeID(stateRoot: home.path) == nil)
    }

    private func settle(_ control: PauseControl) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while control.pending {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(control.error == nil)
    }
}
