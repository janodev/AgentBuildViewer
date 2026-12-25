import LeaseActivity
import Observation

/// Keeps the latest activity while the app runs.
///
/// The kernel does not announce that a process started waiting for a lock, so this has to poll.
@MainActor @Observable
final class ActivityMonitor {
    /// Nil until the first observation finishes.
    private(set) var activity: Activity?

    init() {
        Task { await poll() }
    }

    private func poll() async {
        let observer = ActivityObserver()
        while !Task.isCancelled {
            let latest = await observer.observe()
            // Publishing only changes keeps an unchanged list from being drawn again.
            if latest != activity { activity = latest }
            try? await Task.sleep(for: latest.isIdle ? .seconds(2) : .seconds(1))
        }
    }
}
