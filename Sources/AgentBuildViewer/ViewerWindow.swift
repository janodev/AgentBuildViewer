import AppKit
import LeaseActivity
import SwiftUI

/// The main window: every task, and the details of the selected one.
struct ViewerWindow: View {
    static let id = "main"
    /// What the list adds on both sides of a row.
    private static let margins: CGFloat = 32

    /// Nil until the first observation finishes.
    let activity: Activity?
    @Binding var selection: AgentTask.ID?
    let showsOrigin: Bool
    let control: LeaseControl
    /// The selected task as last seen, so that its details do not disappear with it.
    @State private var lastSeen: AgentTask?
    @State private var tableWidth: CGFloat = 460
    /// False from the moment the details open until the window is back to its size without them.
    @State private var isResizable = true

    var body: some View {
        // Not an inspector: that one animates, reports back late, and does not keep the table's width.
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                table
                Divider()
                // In the toolbar these controls overflow at the default window width.
                PauseButton(control: control, hasTasks: activity?.isIdle == false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Self.margins / 2)
                    .padding(.vertical, 9)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tableWidth = $0 }
            // The window grows and shrinks with the details, and the table stays as it is.
            .frame(
                minWidth: showsDetails ? tableWidth : 380,
                maxWidth: isResizable && !showsDetails ? TaskColumns.maxRowWidth + Self.margins : tableWidth
            )
            if showsDetails {
                Divider()
                details.frame(minWidth: 320, maxWidth: .infinity)
            }
        }
        .frame(minHeight: 240, maxHeight: .infinity)
        .toolbar {
            Button("Details", systemImage: "sidebar.trailing") { selection = showsDetails ? nil : activity?.lines.first?.id }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help(showsDetails ? "Hide details" : "Show details")
                .disabled(!showsDetails && activity?.isIdle != false)
        }
        .navigationTitle(activity.flatMap { $0.isIdle ? nil : $0.summary } ?? "AgentBuild Viewer")
        .onChange(of: activity?.task(selection), initial: true) { _, task in
            if let task { lastSeen = task }
        }
        .task(id: showsDetails) {
            if showsDetails {
                isResizable = false
            } else if (try? await Task.sleep(for: .seconds(0.5))) != nil {
                isResizable = true
            }
        }
        // The Dock icon and the app menu are only useful while there is a window.
        .onAppear { NSApp.setActivationPolicy(.regular) }
        .onDisappear {
            selection = nil
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private var showsDetails: Bool { selection != nil }

    private var table: some View {
        ScrollViewReader { proxy in
            List(selection: $selection) {
                if let activity {
                    TaskRows(
                        activity: activity, width: tableWidth - Self.margins, showsOrigin: showsOrigin, control: control
                    ) { task, row in
                        row.tag(task.id)
                    }
                    .listRowSeparator(.hidden)
                    .listRowInsets(.vertical, 0)
                }
            }
            // A scroll bar takes room as soon as it appears, which would push the columns.
            .scrollIndicators(.never)
            .onChange(of: selection) { _, task in
                if let task { proxy.scrollTo(task) }
            }
            .onChange(of: activity?.task(selection)?.isPromoted) { before, after in
                // The selected wait can jump above the visible rows without a selection change.
                if before == false, after == true, let selection { proxy.scrollTo(selection) }
            }
        }
        .overlay {
            if activity?.isIdle == true { Text("No tasks").foregroundStyle(.supporting) }
        }
    }

    @ViewBuilder
    private var details: some View {
        if let activity, let task = activity.task(selection) ?? lastSeen {
            TaskInspector(task: task, activity: activity, control: control)
        }
    }
}
