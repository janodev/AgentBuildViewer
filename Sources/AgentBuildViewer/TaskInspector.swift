import LeaseActivity
import SwiftUI

/// Everything known about one task.
struct TaskInspector: View {
    let task: AgentTask

    var body: some View {
        Form {
            Section(task.title) {
                LabeledContent(task.phase == .executing ? "Executing since" : "Queued since", value: startTime)
                if let project = task.project { LabeledContent("Project", value: project.label) }
                if let directory = task.directory { LabeledContent("Folder", value: abbreviated(directory)) }
            }
            Section("Command") {
                Text(task.command)
                    .monospaced()
            }
            Section {
                ForEach(task.leases) { LeaseDetail(lease: $0) }
            } header: {
                Text("Leases")
            } footer: {
                if task.coordinatorExited {
                    Label(
                        "The process that took these leases has exited, but one that it started still holds them.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(.red)
                }
            }
            Section("AgentLease") {
                LabeledContent("Process", value: String(task.id.pid))
                if let runID = task.runID { LabeledContent("Run", value: runID) }
                LabeledContent("Registry", value: abbreviated(task.registry))
            }
        }
        .formStyle(.grouped)
        .textSelection(.enabled)
    }

    private var startTime: String {
        let time = task.phaseStart.date.formatted(date: .omitted, time: .standard)
        return task.phaseStart.isExact ? time : "\(time) or earlier"
    }

    private func abbreviated(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}

private struct LeaseDetail: View {
    let lease: Lease

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(lease.displayName)
            Text(state)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var state: String {
        let others = lease.holders.isEmpty ? nil : lease.holders.listed
        guard lease.isHeld else { return others.map { "Waiting, held by \($0)" } ?? "Waiting" }
        guard lease.mode == .shared else { return "Held exclusively" }
        return others.map { "Shared with \($0)" } ?? "Shared"
    }
}
