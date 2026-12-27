import LeaseActivity
import SwiftUI

/// What the table does not say about a task.
struct TaskInspector: View {
    let task: AgentTask
    let activity: Activity
    let control: LeaseControl
    @AppStorage("showsTechnicalDetails") private var showsTechnicalDetails = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                VStack(alignment: .leading, spacing: 12) {
                    Fact("Command", task.command, isCode: true)
                    if let directory = task.directory { Fact("Folder", abbreviated(directory)) }
                    // The time in the table starts over whenever a build queues again.
                    Fact("Launched", PhaseStart(date: task.id.startedAt, isExact: true).description)
                }
                DisclosureGroup("Technical Details", isExpanded: $showsTechnicalDetails) {
                    technicalDetails.padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textSelection(.enabled)
    }

    private var isOver: Bool { activity.task(task.id) == nil }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title)
                .font(.title2.weight(.semibold))
            if let origin = task.origin { Text(origin) }
            if isOver {
                Text("No longer listed").foregroundStyle(.supporting)
            } else if task.phase == .ended {
                Text("Ended, lease still held").foregroundStyle(.supporting)
            } else if let target = task.promotionTarget {
                RunNextButton(target: target, control: control)
                    .id(target)
                    .labelStyle(.titleAndIcon)
                    .padding(.top, 4)
            } else if task.isPromoted {
                Label("Run Next", systemImage: "arrow.up.to.line")
                    .foregroundStyle(.supporting)
            }
        }
    }

    private var technicalDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(task.leases) { lease in
                Fact(lease.isHeld ? (lease.mode == .shared ? "Shared lease" : "Exclusive lease") : "Awaited lease", lease.displayName)
            }
            Fact("Process", String(task.pid))
            if let runID = task.runID { Fact("Run", runID) }
            let registries = Set(task.leases.map(\.id.registry))
            if let id = task.wait?.id {
                Fact("Wait ID", id, isCode: true)
                if registries.count > 1, let registry = task.waitRegistry {
                    Fact("Wait registry", abbreviated(registry))
                }
            }
            Fact("Registry", registries.sorted().map(abbreviated).joined(separator: "\n"))
        }
    }

    private func abbreviated(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}

private struct Fact: View {
    let name: String
    let value: String
    let isCode: Bool

    init(_ name: String, _ value: String, isCode: Bool = false) {
        self.name = name
        self.value = value
        self.isCode = isCode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.subheadline)
                .foregroundStyle(.supporting)
            Text(value)
                .monospaced(isCode)
        }
    }
}
