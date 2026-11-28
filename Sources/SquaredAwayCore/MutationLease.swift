import Foundation
import Darwin

/// One apply or undo at a time per support directory, across engine instances and processes. An
/// exclusive flock on a lock file in the journal folder; BSD flock also conflicts between two opens in
/// the same process, so two engines in one app are serialized too. A second caller is told `busy` at
/// once instead of queueing a preview that would be stale by the time it ran.
final class MutationLease: @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32

    private init(fd: Int32) { self.fd = fd }

    static func acquire(in folder: URL) throws -> MutationLease {
        do {
            try OperationLog.ensurePrivateFolder(folder.deletingLastPathComponent().path, mayAlreadyExist: true)
            try OperationLog.ensurePrivateFolder(folder.path, mayAlreadyExist: true)
        } catch {
            throw SquaredAwayError.operationLog(reason: error.localizedDescription)
        }
        let path = folder.appendingPathComponent("mutation.lock").path
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw SquaredAwayError.operationLog(reason: "the run lock cannot be opened: \(FileOps.errnoText())") }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let busy = errno == EWOULDBLOCK
            let reason = FileOps.errnoText()
            close(fd)
            throw busy ? SquaredAwayError.busy : SquaredAwayError.operationLog(reason: "the run lock failed: \(reason)")
        }
        return MutationLease(fd: fd)
    }

    /// nil when another run holds the lease.
    static func tryAcquire(in folder: URL) throws -> MutationLease? {
        do { return try acquire(in: folder) } catch SquaredAwayError.busy { return nil }
    }

    func release() {
        lock.lock(); defer { lock.unlock() }
        guard fd >= 0 else { return }
        flock(fd, LOCK_UN)
        close(fd)
        fd = -1
    }

    deinit { release() }
}
