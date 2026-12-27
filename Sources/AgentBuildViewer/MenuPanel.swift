import AppKit
import LeaseActivity
import SwiftUI

/// The menu bar icon: filled while something executes, with the number of tasks waiting.
struct MenuBarLabel: View {
    let activity: Activity

    var body: some View {
        HStack {
            Image(systemName: symbol)
                .accessibilityLabel("AgentBuild Viewer: \(activity.summary)")
            if !activity.queued.isEmpty { Text(activity.queued.count, format: .number) }
        }
    }

    private var symbol: String {
        if let pause = activity.pause { return pause.phase == .queued ? "pause.circle" : "pause.circle.fill" }
        if !activity.ended.isEmpty { return "exclamationmark.triangle.fill" }
        return activity.executing.isEmpty ? "hammer" : "hammer.fill"
    }
}

/// What the menu bar icon opens: the same table as the window, and the way to it.
struct MenuPanel: View {
    private static let width: CGFloat = 440
    private static let margin = 6 + TaskButton.margin

    let activity: Activity
    @Binding var selection: AgentTask.ID?
    let showsOrigin: Bool
    let control: LeaseControl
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
            .scrollIndicators(.never)
            .frame(height: min(tasksHeight, 520))
            Divider()
            HStack {
                Button("Open Window") { showWindow() }
                Spacer()
                PauseButton(control: control, hasTasks: !activity.isIdle)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.supporting)
            .padding(.horizontal, Self.margin)
            .padding(.vertical, 10)
        }
        .frame(width: Self.width)
        // The panel is glass, and over some desktops not even white text is readable on it. SwiftUI's
        // background style would make that worse: on glass it brightens in dark mode.
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.6), ignoresSafeAreaEdges: .all)
        .onExitCommand { dismiss() }
    }

    private var tasks: some View {
        // No space between the rows, because the lines that connect them go through.
        VStack(alignment: .leading, spacing: 0) {
            if activity.isIdle {
                Text("No tasks")
                    .foregroundStyle(.supporting)
                    .padding(.vertical, 4)
            }
            TaskRows(
                activity: activity, width: Self.width - 2 * Self.margin, showsOrigin: showsOrigin, control: control
            ) { task, row in
                TaskButton(row: row) {
                    selection = task.id
                    showWindow()
                }
                // Only the highlight reaches into the margin.
                .padding(.horizontal, -TaskButton.margin)
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.vertical, 8)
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
struct TaskButton: View {
    static let margin: CGFloat = 8

    let row: TaskRow
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            row.padding(.horizontal, Self.margin)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(.quaternary.opacity(isHovered ? 1 : 0), in: .rect(cornerRadius: 6))
        .onHover { isHovered = $0 }
    }
}
