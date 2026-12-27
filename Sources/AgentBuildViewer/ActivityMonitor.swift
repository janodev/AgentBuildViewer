import LeaseActivity
import Observation

/// Keeps the latest activity while the app runs.
///
/// The kernel does not announce that a process started waiting for a lock, so this has to poll.
@MainActor @Observable
final class ActivityMonitor {
    /// Nil until the first observation finishes.
    private(set) var activity: Activity?
    let control = LeaseControl()

    init() {
        Task { await poll() }
    }

    private func poll() async {
        let selected = control.root
        let observer = ActivityObserver(controlRoot: selected) { registry in
            registry == selected || (Self.isWatched(registry: selected) && Self.isWatched(registry: registry))
        }
        while !Task.isCancelled {
            let latest = await observer.observe()
            control.refresh()
            // Publishing only changes keeps an unchanged list from being drawn again.
            if latest != activity { activity = latest }
            try? await Task.sleep(for: latest.isIdle ? .seconds(2) : .seconds(1))
        }
    }

    /// Test suites also take leases, in temporary registries that no real build waits for.
    nonisolated static func isWatched(registry: String) -> Bool {
        !["/private/tmp/", "/private/var/folders/"].contains(where: registry.hasPrefix)
    }
}
