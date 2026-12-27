import AgentLeaseCore
import Darwin
import Foundation

/// A lock file inside an AgentLease registry: `<registry>/locks/<digest>.lock`.
///
/// One resource can have a lock in several registries. They are unrelated, and one task can use both.
public struct LockID: Hashable, Sendable {
    public let registry: String
    public let digest: String

    var path: String { "\(registry)/locks/\(digest).lock" }

    public init(registry: String, digest: String) {
        self.registry = registry
        self.digest = digest
    }

    init?(path: String) {
        let tail = path.split(separator: "/").suffix(2)
        guard tail.count == 2, tail.first == "locks", let file = tail.last, file.hasSuffix(".lock") else { return nil }
        let digest = file.dropLast(".lock".count)
        guard digest.utf8.count == 64, digest.utf8.allSatisfy({ (0x30...0x39).contains($0) || (0x61...0x66).contains($0) })
        else { return nil }
        self.init(registry: String(path.dropLast("/locks/".count + file.count)), digest: String(digest))
    }
}

/// One process's open descriptor on a lock file.
struct LockReference: Hashable, Sendable {
    let pid: pid_t
    let lock: LockID
    /// Whether the descriptor owns the lease. If not, the process is waiting for it.
    let isHeld: Bool
}

struct ProcessNode: Hashable, Sendable {
    let identity: ProcessIdentity
    let parent: pid_t
    var isStopped = false
}

/// Read-only queries. Nothing here takes a lock, signals a process, or writes to a registry.
enum Kernel {
    /// XNU's `FWASLOCKED`, set on a file description once `flock` has granted it a lock.
    ///
    /// AgentLease never unlocks a description it keeps open, so on its lock files "was locked"
    /// means "is locked". Descriptor numbers cannot tell the two apart: owned descriptors start
    /// at 64, but a busy adapter's waiting ones do too. Only the SDK's kernel headers define the
    /// constant, so `ActivityObserverTests` checks it against real leases on the running system.
    private static let wasLocked: UInt32 = 0x4000

    /// Every lock file that `pids` have open. The viewer's own descriptors do not count.
    static func lockReferences(of pids: some Sequence<pid_t>) -> Set<LockReference> {
        var references: Set<LockReference> = []
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: 1_024)
        for pid in pids where pid != getpid() {
            for index in 0..<listDescriptors(of: pid, into: &descriptors)
            where descriptors[index].proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
                guard let (path, flags) = lockFile(pid: pid, descriptor: descriptors[index].proc_fd),
                      let lock = LockID(path: path) else { continue }
                references.insert(LockReference(pid: pid, lock: lock, isHeld: flags & wasLocked != 0))
            }
        }
        return references
    }

    static func userProcessIDs() -> [pid_t] {
        let stride = MemoryLayout<pid_t>.stride
        let expected = Int(proc_listpids(UInt32(PROC_UID_ONLY), geteuid(), nil, 0)) / stride
        guard expected > 0 else { return [] }
        // Leave room for processes that start between the two calls.
        var pids = [pid_t](repeating: 0, count: expected + 64)
        let bytes = proc_listpids(UInt32(PROC_UID_ONLY), geteuid(), &pids, Int32(pids.count * stride))
        return pids.prefix(max(0, Int(bytes) / stride)).filter { $0 > 0 }
    }

    static func executable(of pid: pid_t) -> String? {
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &path, UInt32(path.count))
        return length > 0 ? String(decoding: path.prefix(Int(length)), as: UTF8.self) : nil
    }

    /// Nil when the process has exited, even if its parent has not collected it yet.
    static func process(_ pid: pid_t) -> ProcessNode? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let startedAt = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
        return ProcessNode(
            identity: ProcessIdentity(pid: pid, startedAt: Date(timeIntervalSince1970: startedAt)),
            parent: pid_t(info.pbi_ppid),
            isStopped: info.pbi_status == 4  // SSTOP
        )
    }

    static func workingDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    static func arguments(of pid: pid_t) -> [String] {
        var request = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&request, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&request, 3, &bytes, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return [] }
        return parseArguments(bytes.prefix(size))
    }

    /// The layout is the argument count, the executable path, padding, the arguments, then the environment.
    static func parseArguments(_ bytes: ArraySlice<UInt8>) -> [String] {
        let countSize = MemoryLayout<Int32>.size
        guard bytes.count > countSize else { return [] }
        let count = bytes.prefix(countSize).withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var rest = bytes.dropFirst(countSize).drop { $0 != 0 }.drop { $0 == 0 }
        var arguments: [String] = []
        // Stop at the argument count: the environment that follows may contain secrets.
        while arguments.count < count, !rest.isEmpty {
            let argument = rest.prefix { $0 != 0 }
            arguments.append(String(decoding: argument, as: UTF8.self))
            rest = rest.dropFirst(argument.count + 1)
        }
        return arguments
    }

    /// The mode in which a lock file is held, or nil when it is free.
    ///
    /// `F_GETLK` reports the conflicting lock without acquiring one. Probing with `flock` would
    /// briefly own the lease, and could fail a build that asked not to wait.
    static func lockMode(descriptor: Int32) -> LeaseMode? {
        var query = Darwin.flock()
        query.l_type = Int16(F_WRLCK)
        query.l_whence = Int16(SEEK_SET)
        guard fcntl(descriptor, F_GETLK, &query) == 0 else { return nil }
        return switch Int32(query.l_type) {
        case F_RDLCK: .shared
        case F_WRLCK: .exclusive
        default: nil
        }
    }

    private static func listDescriptors(of pid: pid_t, into buffer: inout [proc_fdinfo]) -> Int {
        let stride = MemoryLayout<proc_fdinfo>.stride
        while true {
            let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &buffer, Int32(buffer.count * stride))
            let count = max(0, Int(bytes) / stride)
            if count < buffer.count { return count }
            buffer = Array(repeating: proc_fdinfo(), count: buffer.count * 2)
        }
    }

    /// The path and flags of a descriptor, if its file name ends in ".lock".
    private static func lockFile(pid: pid_t, descriptor: Int32) -> (path: String, flags: UInt32)? {
        var info = vnode_fdinfowithpath()
        let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
        guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvip.vip_path) { buffer -> String? in
            let length = strnlen(buffer.baseAddress!.assumingMemoryBound(to: CChar.self), buffer.count)
            // Thousands of descriptors reach this point, so compare bytes before building a String.
            guard length > 5, memcmp(buffer.baseAddress! + length - 5, ".lock", 5) == 0 else { return nil }
            return String(decoding: buffer.prefix(length), as: UTF8.self)
        }
        return path.map { ($0, info.pfi.fi_openflags) }
    }
}
