import AgentLeaseCore
import AppKit
import Darwin
import Foundation
import Observation
import SwiftUI

/// The command owns the entire pause lifetime. In particular, it must never
/// need an open pipe, running viewer, or writable GUI session to stay alive.
@MainActor @Observable
final class PauseControl {
    private let environment: [String: String]
    let root: String
    private(set) var session: String?
    private(set) var pending = false
    var error: String?

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let selected = environment["AGENTLEASE_COMPILE_HOME"] ?? environment[AgentLeasePaths.homeEnvironmentKey]
            ?? home + "/.agentlease"
        // proc_pidfdinfo reports /private/var even when Foundation abbreviates
        // it to /var. Follow the parent only, as AgentLease does at admission.
        let url = URL(filePath: selected)
        if selected.hasPrefix("/"), let parent = realpath(url.deletingLastPathComponent().path, nil) {
            defer { free(parent) }
            let directory = String(cString: parent)
            root = (directory == "/" ? "" : directory) + "/" + url.lastPathComponent
        } else {
            root = selected
        }
        refresh()
    }

    func refresh() {
        session = PauseSession.activeID(stateRoot: root)
    }

    private var executable: URL? {
        // Finder's PATH usually omits the user's tools directory.
        let tools = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Developer/tools").path
        let directories = (environment["PATH"] ?? "").split(separator: ":").map(String.init) + [tools]
        return directories.lazy.filter { $0.hasPrefix("/") }
            .map { URL(filePath: $0).appending(path: "agentlease") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    func perform(expected: String?) {
        guard !pending else { return }
        refresh()
        guard expected == session else { return }
        guard let executable else {
            error = "Could not find agentlease in PATH or ~/Developer/tools."
            return
        }
        let action = expected == nil ? "pause" : "resume"
        pending = true
        error = nil
        let command = Process()
        command.executableURL = executable
        command.arguments = [action]
        command.environment = environment.merging([AgentLeasePaths.homeEnvironmentKey: root]) { _, new in new }
        command.environment?[PauseSession.resumeSessionKey] = expected
        command.currentDirectoryURL = URL(filePath: "/")
        command.standardInput = FileHandle.nullDevice
        command.standardOutput = FileHandle.nullDevice
        command.standardError = FileHandle.nullDevice
        do {
            try command.run()
        } catch {
            pending = false
            self.error = error.localizedDescription
            return
        }
        // Both views share this gate. Wait for kernel acknowledgement and
        // absorb double clicks before exposing the opposite action.
        Task {
            let deadline = ContinuousClock.now + .seconds(6)
            while session == expected && command.isRunning && ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
                refresh()
            }
            try? await Task.sleep(for: .seconds(max(0.75, NSEvent.doubleClickInterval)))
            refresh()
            if session == expected {
                error = "Could not \(action). Check the policy and run agentlease \(action) in Terminal for details."
            }
            pending = false
        }
    }
}

struct PauseButton: View {
    let control: PauseControl

    @State private var showsCompatibility = false

    private static let compatibility = """
        Only rebuilt tools and adapters honor priority and yield to a pending pause. Older versions silently ignore \
        AGENTLEASE_PRIORITY, even if its value is invalid. If older jobs keep starting, a pause or performance test \
        can wait indefinitely. Once paused, the locks block older jobs too.
        """

    var body: some View {
        let session = control.session
        HStack(spacing: 12) {
            Button(session == nil ? "Pause" : "Resume", systemImage: session == nil ? "pause.fill" : "play.fill") {
                control.perform(expected: session)
            }
            .labelStyle(.titleAndIcon)
            .accessibilityLabel(session == nil ? "Pause" : "Resume")
            .disabled(control.pending)
            .help(session == nil ? "Wait for running work to finish and pause new work" : "Cancel the pause and allow new work")

            Button("Rebuilt tools only", systemImage: "info.circle") {
                showsCompatibility = true
            }
            .labelStyle(.titleAndIcon)
            .font(.callout)
            .buttonStyle(.plain)
            .foregroundStyle(.supporting)
            .accessibilityLabel("Rebuilt tools only")
            .help(Self.compatibility)
            .accessibilityHint(Self.compatibility)
            .popover(isPresented: $showsCompatibility) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pause and priority").font(.headline)
                    Text(Self.compatibility).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Color.primary)
                .frame(width: 285)
                .padding()
            }
        }
        .alert("AgentLease", isPresented: Binding(
            get: { control.error != nil }, set: { if !$0 { control.error = nil } }
        )) {
            Button("OK") { control.error = nil }
        } message: {
            Text(control.error ?? "")
        }
    }
}
