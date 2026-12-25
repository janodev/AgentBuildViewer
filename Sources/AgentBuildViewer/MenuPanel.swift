import AppKit
import LeaseActivity
import SwiftUI

/// The menu bar icon: filled while something executes, with the number of tasks waiting.
struct MenuBarLabel: View {
    let activity: Activity

    var body: some View {
        HStack {
            Image(systemName: activity.executing.isEmpty ? "hammer" : "hammer.fill")
                .accessibilityLabel("AgentBuild Viewer: \(activity.summary)")
            if !activity.queued.isEmpty { Text(activity.queued.count, format: .number) }
        }
    }
}

/// What the menu bar icon opens: a compact list of tasks, and the way to the window.
struct MenuPanel: View {
    let activity: Activity
    @Binding var selection: AgentTask.ID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    @State private var tasksHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The panel is as tall as its content, and a scroll view has no height of its own.
            ScrollView {
                tasks.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tasksHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(tasksHeight, 420))
            Divider()
            HStack {
                Button("Open Window") { showWindow() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .padding(12)
        }
        .frame(width: 360)
    }

    private var tasks: some View {
        VStack(alignment: .leading, spacing: 2) {
            if activity.isIdle {
                Text("No tasks")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            section("Executing", activity.executing)
            section("Queued", activity.queued)
        }
        .padding(6)
    }

    @ViewBuilder
    private func section(_ title: String, _ tasks: [AgentTask]) -> some View {
        if !tasks.isEmpty {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.top, 6)
            ForEach(tasks) { task in
                MenuRow(task: task) {
                    selection = task.id
                    showWindow()
                }
            }
        }
    }

    private func showWindow() {
        dismiss()
        // Only a regular app can come to the front, so this cannot wait for the window to appear.
        NSApp.setActivationPolicy(.regular)
        openWindow(id: ViewerWindow.id)
        NSApp.activate()
    }
}

/// A task that highlights under the pointer, as menu items do.
private struct MenuRow: View {
    let task: AgentTask
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            TaskRow(task: task)
                .padding(.horizontal, 8)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(.quaternary.opacity(isHovered ? 1 : 0), in: .rect(cornerRadius: 6))
        .onHover { isHovered = $0 }
    }
}
