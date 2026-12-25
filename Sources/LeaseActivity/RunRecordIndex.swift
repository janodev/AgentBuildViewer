import AgentLeaseCore
import Darwin
import Foundation

/// The run records of live processes in one registry.
///
/// A registry keeps thousands of old records, and their state is no evidence of life: `exec` runs
/// stay at `handoffPrepared` forever, and a killed coordinator stays at `acquiring`. So records only
/// describe tasks that the kernel already reports, and each file is read once per change.
struct RunRecordIndex {
    struct Entry {
        let record: RunRecord
        let startedAt: Date
        /// When the record last changed state.
        let modified: Date
        let digests: Set<String>
    }

    private let directory: String
    private var directoryModified: Date?
    /// Records are replaced by rename, so a new version always has a new inode.
    private var inspected: Set<UInt64> = []
    private var entries: [String: Entry] = [:]

    init(registry: String) {
        directory = registry + "/runs"
    }

    /// Reads records that changed since the last call. Files older than `earliest`, the start of the
    /// oldest process of interest, cannot belong to a live task and are never opened.
    mutating func refresh(since earliest: Date, livePIDs: Set<pid_t>) {
        entries = entries.filter { _, entry in
            livePIDs.contains(entry.record.coordinatorPID) || entry.record.childPID.map(livePIDs.contains) == true
        }
        var status = stat()
        guard stat(directory, &status) == 0 else { return }
        let modified = Date(status.st_mtimespec)
        guard modified != directoryModified, let stream = opendir(directory) else { return }
        defer { closedir(stream) }
        directoryModified = modified
        while let item = readdir(stream) {
            let inode = item.pointee.d_ino
            guard !inspected.contains(inode) else { continue }
            let name = withUnsafeBytes(of: item.pointee.d_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            // A temporary file keeps its inode when it is renamed into place, so leave it uninspected.
            guard name.hasSuffix(".json") else { continue }
            inspected.insert(inode)
            guard fstatat(dirfd(stream), name, &status, AT_SYMLINK_NOFOLLOW) == 0,
                  Date(status.st_mtimespec) >= earliest else { continue }
            read(name, modified: Date(status.st_mtimespec))
        }
    }

    var resourceNames: Set<String> { Set(entries.values.flatMap(\.record.resources)) }

    /// The latest record that `process` published for any of `digests`.
    func entry(for process: ProcessIdentity, digests: Set<String>) -> Entry? {
        entries.values.filter { entry in
            guard !entry.digests.isDisjoint(with: digests) else { return false }
            // Comparing start times rules out an unrelated process that reused the identifier.
            if entry.record.coordinatorPID == process.pid { return entry.startedAt >= process.startedAt }
            return entry.record.childPID == process.pid && process.startedAt >= entry.startedAt
        }
        .max { $0.startedAt < $1.startedAt }
    }

    private mutating func read(_ name: String, modified: Date) {
        guard let data = FileManager.default.contents(atPath: "\(directory)/\(name)"),
              let record = try? JSONDecoder().decode(RunRecord.self, from: data),
              let startedAt = Self.date(record.startedAt) else { return }
        switch record.state {
        case .acquiring, .acquired, .handoffPrepared, .running:
            let digests = Set(record.resourceLeases.map(\.resource.lockDigest))
            entries[name] = Entry(record: record, startedAt: startedAt, modified: modified, digests: digests)
        case .exited, .failed, .signalled:
            entries[name] = nil
        }
    }

    static func date(_ timestamp: String) -> Date? {
        try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(timestamp)
    }
}
