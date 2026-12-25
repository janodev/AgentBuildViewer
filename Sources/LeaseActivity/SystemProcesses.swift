import Darwin
import Foundation

/// The processes that belong to macOS itself, such as Finder and hundreds of background agents.
///
/// They have most of a Mac's files open, so skipping them makes a scan about five times cheaper,
/// and the viewer scans for as long as it runs. It cannot hide a task: nothing that takes leases
/// can be installed on the read-only system volume.
struct SystemProcesses {
    private var known: Set<pid_t> = []

    mutating func removed(from pids: Set<pid_t>) -> [pid_t] {
        // An identifier that is gone may come back as another program.
        known.formIntersection(pids)
        return pids.filter { pid in
            if known.contains(pid) { return false }
            guard Self.isSystemProcess(pid) else { return true }
            known.insert(pid)
            return false
        }
    }

    private static func isSystemProcess(_ pid: pid_t) -> Bool {
        guard let path = Kernel.executable(of: pid), path.hasPrefix("/System/") || path.hasPrefix("/usr/libexec/")
        else { return false }
        // launchd starts each program as a system helper that then turns into the program itself, so
        // a new process is not known yet.
        guard let process = Kernel.process(pid) else { return false }
        return process.identity.startedAt < Date() - 10
    }
}
