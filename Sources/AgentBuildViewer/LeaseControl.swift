import AgentLeaseCore
import AppKit
import Darwin
import Foundation
import LeaseActivity
import Observation
import SwiftUI

/// The command owns the entire pause lifetime. In particular, it must never
/// need an open pipe, running viewer, or writable GUI session to stay alive.
@MainActor @Observable
final class LeaseControl {
    private let environment: [String: String]
    let root: String
    private(set) var session: String?
    private(set) var pending = false
    private(set) var promoting = Set<PromotionTarget>()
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

    private func command(_ arguments: [String], registry: String, session: String? = nil) -> Process? {
        guard let executable else {
            error = "Could not find agentlease in PATH or ~/Developer/tools."
            return nil
        }
        error = nil
        let command = Process()
        command.executableURL = executable
        command.arguments = arguments
        command.environment = environment.merging([AgentLeasePaths.homeEnvironmentKey: registry]) { _, new in new }
        command.environment?[PauseSession.resumeSessionKey] = session
        command.currentDirectoryURL = URL(filePath: "/")
        command.standardInput = FileHandle.nullDevice
        command.standardOutput = FileHandle.nullDevice
        command.standardError = FileHandle.nullDevice
        return command
    }

    /// Keep a stale menu item bound to the wait it displayed, including its registry.
    func promote(_ target: PromotionTarget) {
        let id = target.waitID.uuidString
        let file = target.registry + "/" + WaitRecord.directoryName + "/" + id + ".json"
        guard !promoting.contains(target), let wait = WaitRecord.live(at: file),
              wait.id == id, !wait.isPromoted, wait.isPause == false,
              let command = command(["promote", id], registry: target.registry) else { return }
        promoting.insert(target)
        command.terminationHandler = { [weak self] process in
            // A wait can finish or stop between the click and the command.
            let failed = process.terminationReason != .exit || ![0, 1].contains(process.terminationStatus)
            Task { @MainActor in
                self?.promoting.remove(target)
                if failed {
                    self?.error = "Run Next could not be confirmed. Check agentlease queue in the task’s registry."
                }
            }
        }
        do {
            try command.run()
        } catch {
            promoting.remove(target)
            self.error = error.localizedDescription
        }
    }

    func togglePause(expected: String?) {
        guard !pending else { return }
        refresh()
        guard expected == session else { return }
        let action = expected == nil ? "pause" : "resume"
        guard let command = command([action], registry: root, session: expected) else { return }
        pending = true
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
    let control: LeaseControl
    let hasTasks: Bool

    @State private var showsExplanation = false

    private static let explanation = "Pause prevents new tasks from starting. Tasks that are already running will finish."

    var body: some View {
        let session = control.session
        HStack(spacing: 12) {
            Button(session == nil ? "Pause" : "Resume", systemImage: session == nil ? "pause.fill" : "play.fill") {
                control.togglePause(expected: session)
            }
            .labelStyle(.titleAndIcon)
            .accessibilityLabel(session == nil ? "Pause" : "Resume")
            // Resume always works, also after the last task has ended.
            .disabled(control.pending || session == nil && !hasTasks)
            .help(session == nil ? "Prevent new tasks from starting" : "Let new tasks start again")

            Button("About Pause", systemImage: "info.circle") {
                showsExplanation = true
            }
            .labelStyle(.iconOnly)
            .font(.callout)
            .buttonStyle(.plain)
            .foregroundStyle(.supporting)
            .accessibilityLabel("About Pause")
            .help(Self.explanation)
            .accessibilityHint(Self.explanation)
            .popover(isPresented: $showsExplanation) {
                Text(Self.explanation)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color.primary)
                    .frame(width: 285, alignment: .leading)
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

struct RunNextButton: View {
    let target: PromotionTarget
    let control: LeaseControl

    var body: some View {
        Button("Run Next", systemImage: "arrow.up.to.line") { control.promote(target) }
            .disabled(control.promoting.contains(target))
            .help("Move this wait ahead of high-priority work, after any pause")
    }
}
