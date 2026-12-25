import AgentLeaseCore
import Darwin
import Foundation

/// What a lock file says about itself, read without taking the lock.
struct LockObservation: Sendable {
    /// Nil when nothing holds the lock.
    var mode: LeaseMode?
    /// The last exclusive owner. It describes the current one only while `mode` is exclusive,
    /// because shared owners leave it untouched.
    var metadata: LockMetadata?
    /// Taking a lease updates the file. For an exclusive owner this is when it got the lease, and
    /// for shared owners it is when the latest of them did.
    var modified: Date

    var owner: LockMetadata? { mode == .exclusive ? metadata : nil }
}

extension LockObservation {
    init?(reading lock: LockID) {
        let descriptor = open(lock.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { return nil }
        self.init(
            mode: Kernel.lockMode(descriptor: descriptor),
            metadata: Self.metadata(descriptor: descriptor, digest: lock.digest),
            modified: Date(status.st_mtimespec)
        )
    }

    /// Owners rewrite the metadata in place, so a read can catch it empty or incomplete. That
    /// counts as missing until the next observation.
    private static func metadata(descriptor: Int32, digest: String) -> LockMetadata? {
        var bytes = [UInt8](repeating: 0, count: FileLock.maximumMetadataBytes)
        let count = pread(descriptor, &bytes, bytes.count, 0)
        guard count > 0,
              let metadata = try? JSONDecoder().decode(LockMetadata.self, from: Data(bytes.prefix(count))),
              let resource = try? ResourceName(metadata.resourceName), resource.lockDigest == digest
        else { return nil }
        return metadata
    }
}

extension Date {
    init(_ time: timespec) {
        self.init(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000)
    }
}
