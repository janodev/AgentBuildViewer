import AppKit
import LeaseActivity
import SwiftUI

/// The main window: every task, and the details of the selected one.
struct ViewerWindow: View {
    static let id = "main"

    /// Nil until the first observation finishes.
    let activity: Activity?
    @Binding var selection: AgentTask.ID?

    var body: some View {
        List(selection: $selection) {
            if let activity {
                TaskSection(title: "Executing", tasks: activity.executing)
                TaskSection(title: "Queued", tasks: activity.queued)
            }
        }
        .overlay {
            if activity?.isIdle == true {
                ContentUnavailableView(
                    "No Tasks", systemImage: "hammer",
                    description: Text("Builds and tests that use AgentBuild or AgentLease appear here while they run or wait.")
                )
            }
        }
        // The list keeps this width when the details open, so a narrow window grows.
        .frame(minWidth: 380, minHeight: 240)
        .inspector(isPresented: isInspecting) {
            if let task = activity?.task(selection) {
                TaskInspector(task: task)
                    .inspectorColumnWidth(min: 260, ideal: 340, max: 520)
            }
        }
        .navigationSubtitle(activity?.summary ?? "")
        // The Dock icon and the app menu are only useful while there is a window.
        .onAppear { NSApp.setActivationPolicy(.regular) }
        .onDisappear { NSApp.setActivationPolicy(.accessory) }
    }

    /// Details follow the selection, and go away with the task they describe.
    private var isInspecting: Binding<Bool> {
        Binding { activity?.task(selection) != nil } set: { if !$0 { selection = nil } }
    }
}

private struct TaskSection: View {
    let title: String
    let tasks: [AgentTask]

    var body: some View {
        if !tasks.isEmpty {
            Section(title) {
                ForEach(tasks) { TaskRow(task: $0) }
            }
        }
    }
}
