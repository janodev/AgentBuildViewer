import AgentLeaseCore
import Darwin
import Foundation

/// Since when the processes of one registry wait for their leases.
///
/// A wait record is removed when the wait ends, unless its process was killed. So, like a run record,
/// it only describes tasks that the kernel already reports.
struct WaitRecordIndex {
    private struct Entry {
        let pid: pid_t
        let digests: Set<String>
        let resourceNames: [String]
        let startedAt: Date
    }

    private let directory: String
    private var directoryModified: Date?
    /// By file name. Every wait has a new one, and nil marks a file that is of no use.
    private var entries: [String: Entry?] = [:]

    init(registry: String) {
        directory = registry + "/" + WaitRecord.directoryName
    }

    var resourceNames: Set<String> { Set(entries.values.flatMap { $0?.resourceNames ?? [] }) }

    /// Reads the records of waits that began since the last call, and forgets those that ended.
    mutating func refresh() {
        var status = stat()
        guard stat(directory, &status) == 0 else { return }
        let modified = Date(status.st_mtimespec)
        guard modified != directoryModified,
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return }
        directoryModified = modified
        entries = names.filter { $0.hasSuffix(".json") }.reduce(into: [:]) { result, name in
            result[name] = .some(entries[name] ?? read(name))
        }
    }

    /// When `process` began its current wait for any of `digests`.
    func start(for process: ProcessIdentity, digests: Set<String>) -> Date? {
        entries.values.compactMap(\.self).filter { entry in
            // Comparing start times rules out an unrelated process that reused the identifier.
            entry.pid == process.pid && entry.startedAt >= process.startedAt && !entry.digests.isDisjoint(with: digests)
        }
        .map(\.startedAt).max()
    }

    private func read(_ name: String) -> Entry? {
        guard let data = FileManager.default.contents(atPath: "\(directory)/\(name)"),
              let record = try? JSONDecoder().decode(WaitRecord.self, from: data),
              let startedAt = RunRecordIndex.date(record.startedAt) else { return nil }
        return Entry(
            pid: record.coordinatorPID,
            digests: Set(record.resourceLeases.map(\.resource.lockDigest)),
            resourceNames: record.resourceLeases.map(\.resource.value),
            startedAt: startedAt
        )
    }
}
