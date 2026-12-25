import LeaseActivity
import SwiftUI

@main
struct AgentBuildViewerApp: App {
    @State private var monitor = ActivityMonitor()
    @State private var selection: AgentTask.ID?

    var body: some Scene {
        Window("AgentBuild Viewer", id: ViewerWindow.id) {
            ViewerWindow(activity: monitor.activity, selection: $selection)
        }
        .defaultSize(width: 460, height: 360)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(replacing: .help) {}
        }

        MenuBarExtra {
            MenuPanel(activity: monitor.activity ?? .idle, selection: $selection)
        } label: {
            MenuBarLabel(activity: monitor.activity ?? .idle)
        }
        .menuBarExtraStyle(.window)
    }
}
