import LeaseActivity
import SwiftUI

@main
struct AgentBuildViewerApp: App {
    @State private var monitor = ActivityMonitor()
    @State private var selection: AgentTask.ID?
    @AppStorage("showsWorktrees") private var showsWorktrees = true

    var body: some Scene {
        Window("AgentBuild Viewer", id: ViewerWindow.id) {
            ViewerWindow(activity: monitor.activity, selection: $selection, showsOrigin: showsWorktrees, control: monitor.control)
        }
        .defaultSize(width: 460, height: 360)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(replacing: .help) {}
            CommandGroup(before: .toolbar) { Toggle("Show Worktrees", isOn: $showsWorktrees) }
        }

        MenuBarExtra {
            MenuPanel(activity: monitor.activity ?? .idle, selection: $selection, showsOrigin: showsWorktrees, control: monitor.control)
        } label: {
            MenuBarLabel(activity: monitor.activity ?? .idle)
        }
        .menuBarExtraStyle(.window)
    }
}
