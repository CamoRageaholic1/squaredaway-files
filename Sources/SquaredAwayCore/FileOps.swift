import Foundation
import Darwin

/// The only code that changes the disk. Moves happen between open directory handles whose real
/// locations were checked, so swapping a folder for a symlink after the check cannot redirect them,
/// and every rename is RENAME_EXCL, so nothing is ever overwritten. Removal means the Trash.
enum FileOps {
    struct Failure: Error, LocalizedError {
        let message: String
        let code: Int32
        init(_ message: String, code: Int32 = 0) { self.message = message; self.code = code }
        var errorDescription: String? { message }
    }

    /// An open directory and where it really is.
    final class Folder {
        let fd: Int32
        let realPath: String
        let device: Int64
        init(fd: Int32) throws {
            self.fd = fd
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            var st = stat()
            guard fcntl(fd, F_GETPATH, &buffer) == 0, fstat(fd, &st) == 0 else {
                close(fd)
                throw Failure("A folder's location could not be read.")
            }
            realPath = String(cString: buffer)
            device = Int64(st.st_dev)
        }
        deinit { close(fd) }

        /// The folder this handle holds is still at the place it was opened at (a folder moved away keeps
        /// its handle, so a step must ask before acting through it).
        var isStillAtItsPlace: Bool {
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return false }
            return Paths.sameBytes(String(cString: buffer), realPath)
        }
    }

    static func errnoText() -> String { String(cString: strerror(errno)) }

    /// SR-B5, the last line of defence: every name handed to a syscall relative to a folder handle must
    /// be exactly one component. Callers already guarantee this; this layer does not trust them (SEC-046).
    static func requireOneComponent(_ name: String) throws {
        let bytes = Array(name.utf8)
        guard !bytes.isEmpty, bytes != [0x2E], bytes != [0x2E, 0x2E], !bytes.contains(0x2F), !bytes.contains(0) else {
            throw Failure("\(name.debugDescription) is not a single file name; nothing was changed.")
        }
    }

    /// Opens the folder by its canonical spelling with O_NOFOLLOW_ANY: if any component became a link
    /// after the check, the kernel refuses (ELOOP) instead of following it (SR-B2).
    static func openFolder(_ path: String) throws -> Folder {
        let fd = open(Paths.canonicalFolder(path), O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw Failure("The folder \(path) cannot be opened: \(errnoText()).", code: errno) }
        return try Folder(fd: fd)
    }

    /// Opens `path`, creating missing folders one at a time. Each new folder is checked where it really
    /// lands before it is made, and opened without following links right after.
    static func openOrCreateFolder(_ path: String, gate: SafetyGate) throws -> (Folder, created: [(String, FileIdentity)]) {
        let (existing, missing) = try nearestExistingFolder(path)
        var folder = existing
        var created: [(String, FileIdentity)] = []
        for name in missing {
            let target = try creatableFolder(name, in: folder.realPath, gate: gate)
            guard mkdirat(folder.fd, name, 0o777) == 0 else {
                throw Failure("The folder \(target) could not be created: \(errnoText()).")
            }
            let next = openat(folder.fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { throw Failure("The new folder \(target) could not be opened: \(errnoText()).") }
            folder = try Folder(fd: next)
            if let id = identity(in: folder) { created.append((folder.realPath, id)) }
        }
        return (folder, created)
    }

    /// The deepest folder of `path` that exists (opened without following links) and the names below it that do not.
    private static func nearestExistingFolder(_ path: String) throws -> (Folder, missing: [String]) {
        var existing = Paths.canonicalFolder(path)
        var missing: [String] = []
        var fd: Int32
        while true {
            fd = open(existing, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
            if fd >= 0 { break }
            guard errno == ENOENT, existing != "/" else {
                throw Failure("The folder \(existing) cannot be opened: \(errnoText()).")
            }
            missing.insert(Paths.lastComponent(existing), at: 0)
            existing = Paths.parent(existing)
        }
        return (try Folder(fd: fd), missing)
    }

    /// Where a missing folder `name` would land under `parentReal`, refused unless it may be created there.
    private static func creatableFolder(_ name: String, in parentReal: String, gate: SafetyGate) throws -> String {
        try requireOneComponent(name)
        let target = Paths.join(parentReal, name)
        guard gate.isGranted(canonical: target), !ProtectedPaths.isProtectedDestination(target) else {
            throw Failure("\(target) is outside the added folders or protected.")
        }
        return target
    }

    /// Read-only twin of `openOrCreateFolder`: where `path` is, or would be created, after the same checks.
    /// Creates nothing. `folder` is nil when part of the path does not exist yet.
    /// `device` is the volume the folder is or would be on, and `existingReal` the deepest folder of it that
    /// exists now (where a missing folder would be created).
    static func resolveFolder(_ path: String, gate: SafetyGate) throws -> (realPath: String, folder: Folder?, device: Int64, existingReal: String) {
        let (existing, missing) = try nearestExistingFolder(path)
        var real = existing.realPath
        for name in missing { real = try creatableFolder(name, in: real, gate: gate) }
        return (real, missing.isEmpty ? existing : nil, existing.device, existing.realPath)
    }

    /// SEC-051: whether a place may be changed, as far as its flags and permissions tell. Read-only. What
    /// cannot be settled is refused; access lists, system protection and a disk that goes away are not
    /// seen in advance (a documented limit: undo checks again at the syscall and says why it skipped).
    enum Changeable {
        static let lockFlags = UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND)

        /// The item or folder at `path` (canonical) carries no lock or append-only flag.
        @discardableResult
        static func requireUnlocked(_ path: String, _ label: String) throws -> stat {
            var st = stat()
            guard lstat(path, &st) == 0 else { throw unsettled(label) }
            guard st.st_flags & lockFlags == 0 else { throw Failure("\(label) is locked, so it cannot be changed right now.") }
            return st
        }

        /// This process may write to `path` (for a folder: add or remove names in it). Also refuses a
        /// read-only volume.
        static func requireWritable(_ path: String, _ label: String) throws {
            guard faccessat(AT_FDCWD, path, W_OK, AT_EACCESS) != 0 else { return }
            switch errno {
            case EACCES, EPERM, EROFS: throw Failure("\(label) is read-only, so it cannot be changed right now.")
            default: throw unsettled(label)
            }
        }

        static func requireReadable(_ path: String, _ label: String) throws {
            guard faccessat(AT_FDCWD, path, R_OK, AT_EACCESS) != 0 else { return }
            throw errno == EACCES || errno == EPERM ? Failure("\(label) cannot be read, so it cannot be copied back right now.") : unsettled(label)
        }

        static func unsettled(_ label: String) -> Failure {
            Failure("Whether \(label) may be changed cannot be checked right now, so it is not promised.")
        }
    }

    static func identity(in folder: Folder, _ name: String) -> FileIdentity? {
        guard (try? requireOneComponent(name)) != nil else { return nil }
        var st = stat()
        guard fstatat(folder.fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
        let type = st.st_mode & S_IFMT
        return FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino),
                            isDirectory: type == S_IFDIR, isSymlink: type == S_IFLNK)
    }

    static func identity(in folder: Folder) -> FileIdentity? {
        var st = stat()
        guard fstat(folder.fd, &st) == 0 else { return nil }
        return FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino), isDirectory: true, isSymlink: false)
    }

    /// Same-volume move. The kernel refuses atomically if anything exists at the destination.
    static func renameExclusive(_ from: Folder, _ fromName: String, _ to: Folder, _ toName: String) throws {
        try requireOneComponent(fromName)
        try requireOneComponent(toName)
        // RENAME_RESOLVE_BENEATH makes the kernel refuse any resolution that leaves the folders. A macOS
        // that does not know the flag answers EINVAL without changing anything, so it is retried without.
        let base = UInt32(RENAME_EXCL) | UInt32(RENAME_NOFOLLOW_ANY)
        var rc = renameatx_np(from.fd, fromName, to.fd, toName, base | UInt32(RENAME_RESOLVE_BENEATH))
        if rc != 0, errno == EINVAL { rc = renameatx_np(from.fd, fromName, to.fd, toName, base) }
        guard rc == 0 else {
            if errno == EEXIST { throw Failure("\(Paths.join(to.realPath, toName)) already exists, and nothing is ever overwritten.") }
            throw Failure("Moving \(fromName) failed: \(errnoText()).")
        }
    }

    /// Same, from an absolute path, for a source folder this process may not open (the Trash, which
    /// privacy protection keeps unlistable) but may rename out of.
    static func renameExclusive(path from: String, _ to: Folder, _ toName: String) throws {
        try requireOneComponent(toName)
        guard renameatx_np(AT_FDCWD, Paths.canonicalItem(from), to.fd, toName,
                           UInt32(RENAME_EXCL) | UInt32(RENAME_NOFOLLOW_ANY)) == 0 else {
            if errno == EEXIST { throw Failure("\(Paths.join(to.realPath, toName)) already exists, and nothing is ever overwritten.") }
            throw Failure("Moving \(from) failed: \(errnoText()).")
        }
    }

    /// Moves an item to the Trash and returns where it went.
    /// Runs once per item, so Foundation's autoreleased objects are drained here, not when the thread idles.
    static func trash(_ path: String) throws -> String? {
        try autoreleasepool {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
            return resulting?.path
        }
    }

    /// Cross-volume copy (SR-C5): copyfile with EXCL and NOFOLLOW into a new hidden name, every copied
    /// file flushed to the device with F_FULLFSYNC, then compared with the original (type, size, bytes,
    /// extended attributes, link text). Only a copy that is on the disk and identical is trusted.
    static func copyVerified(from source: String, to destination: String) throws {
        var st = stat()
        guard lstat(source, &st) == 0 else { throw Failure("\(source) is gone.") }
        var flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW)
        if st.st_mode & S_IFMT == S_IFDIR { flags |= copyfile_flags_t(COPYFILE_RECURSIVE) }
        guard copyfile(source, destination, nil, flags) == 0 else { throw Failure("Copying \(source) failed: \(errnoText()).") }
        try flushTree(destination)
        guard try sameTree(source, destination) else { throw Failure("The copy of \(source) does not match the original.") }
    }

    /// F_FULLFSYNC on every regular file and folder of the copy: fsync alone leaves data in the drive cache.
    private static func flushTree(_ root: String) throws {
        try FTSWalk.run(root) { _, entry, info, _ in
            guard info == FTS_F || info == FTS_DP, let p = entry.pointee.fts_path else { return }
            let fd = open(p, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw Failure("The copy could not be flushed: \(errnoText()).") }
            defer { close(fd) }
            guard fcntl(fd, F_FULLFSYNC) == 0 else { throw Failure("The copy could not be flushed to the disk: \(errnoText()).") }
        }
    }

    private static func sameTree(_ a: String, _ b: String) throws -> Bool {
        var sa = stat(), sb = stat()
        guard lstat(a, &sa) == 0, lstat(b, &sb) == 0, sa.st_mode & S_IFMT == sb.st_mode & S_IFMT else { return false }
        let copied = xattrs(b)
        guard xattrs(a).allSatisfy({ key, value in copied[key] == value }) else { return false }
        switch sa.st_mode & S_IFMT {
        case S_IFLNK:
            return (try? FileManager.default.destinationOfSymbolicLink(atPath: a)) ==
                (try? FileManager.default.destinationOfSymbolicLink(atPath: b))
        case S_IFREG:
            guard sa.st_size == sb.st_size else { return false }
            return try sameBytes(a, b)
        case S_IFDIR:
            let fm = FileManager.default
            let left = try fm.contentsOfDirectory(atPath: a).sorted(), right = try fm.contentsOfDirectory(atPath: b).sorted()
            guard left == right else { return false }
            for name in left {
                if try !sameTree(Paths.join(a, name), Paths.join(b, name)) { return false }
            }
            return true
        default:
            return false   // pipes, devices and sockets are never copied (SR-C7)
        }
    }

    /// Extended attributes by name, without following links. The copy may gain system attributes, so
    /// only the original's are compared; com.apple.provenance is per-file system state, not user data.
    private static func xattrs(_ path: String) -> [String: Data] {
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [:] }
        var names = [CChar](repeating: 0, count: size)
        guard listxattr(path, &names, size, XATTR_NOFOLLOW) == size else { return [:] }
        var result: [String: Data] = [:]
        for name in String(decoding: names.map { UInt8(bitPattern: $0) }, as: UTF8.self).split(separator: "\0") {
            let key = String(name)
            if key == "com.apple.provenance" { continue }
            let n = getxattr(path, key, nil, 0, 0, XATTR_NOFOLLOW)
            guard n >= 0 else { continue }
            var data = Data(count: n)
            _ = data.withUnsafeMutableBytes { getxattr(path, key, $0.baseAddress, n, 0, XATTR_NOFOLLOW) }
            result[key] = data
        }
        return result
    }

    private static func sameBytes(_ a: String, _ b: String) throws -> Bool {
        guard let ha = FileHandle(forReadingAtPath: a), let hb = FileHandle(forReadingAtPath: b) else { return false }
        defer { try? ha.close(); try? hb.close() }
        while true {
            let ca = try ha.read(upToCount: 1 << 20) ?? Data(), cb = try hb.read(upToCount: 1 << 20) ?? Data()
            if ca != cb { return false }
            if ca.isEmpty { return true }
        }
    }
}

extension FileIdentity {
    func isSameItem(_ other: FileIdentity) -> Bool { device == other.device && inode == other.inode }
}

/// One move, used by apply and by undo. Re-checks everything against the open folders right before
/// the rename and reports each stage to the log through the hooks before it happens.
struct Mover {
    let gate: SafetyGate
    /// Identifies the run and entry in temporary names, so recovery can recognize them.
    var tempTag: String = String(UUID().uuidString.prefix(8))
    var onCreatedFolder: (String, FileIdentity) async throws -> Void = { _, _ in }
    var onStart: (_ tempPath: String?, _ crossVolume: Bool) async throws -> Void = { _, _ in }
    var onCopied: (_ copyInode: UInt64) async throws -> Void = { _ in }
    /// SEC-053: the identity of the engine's own folder for a cross-volume copy, before any byte goes into it.
    var onTempCreated: (_ folderInode: UInt64) async throws -> Void = { _ in }
    var onSourceTrashed: (_ trashPath: String) async throws -> Void = { _ in }
    /// Current grants, read again after every journal write (the write can block while a folder is removed).
    var currentGrants: (@Sendable () async -> [URL])?

    /// Where a move may take its source from. Every move checks it (SEC-048: undo once did not, so a
    /// forged journal entry could pull an outside file into a root).
    enum SourceRule: Sendable {
        /// Inside a granted root and not protected: apply, and undo of a move or rename.
        case granted
        /// Directly inside the Trash folder of the item's own volume: undo putting a trashed item back.
        case trash
    }

    /// `expected` is the identity the caller verified; `source` says where the source may be (undo's
    /// source may sit in the Trash and is vouched for by its recorded identity instead.
    /// The item sits at the top level of the Trash folder of its own volume (canonical, byte-wise).
    /// The volume is taken from the parent folder, so the item itself is never looked at (SEC-050).
    static func isDirectlyInTrash(_ canonicalPath: String) -> Bool {
        autoreleasepool {
            guard let trash = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                           appropriateFor: URL(fileURLWithPath: Paths.parent(canonicalPath)), create: false)
            else { return false }
            return Paths.sameKey(Paths.parent(canonicalPath), Paths.canonicalFolder(trash.path))
        }
    }

    /// The source as `move` sees it, after the checks it makes before changing anything.
    private struct Source {
        let folder: FileOps.Folder?   // nil for the Trash, which can be renamed out of but not opened
        let name: String
        let real: String
        let identity: FileIdentity
    }

    private func checkedSource(_ from: String, expected: FileIdentity, rule: SourceRule) throws -> Source {
        let srcName = Paths.lastComponent(from)
        var srcFolder: FileOps.Folder?
        do { srcFolder = try FileOps.openFolder(Paths.parent(from)) }
        catch let e as FileOps.Failure where rule == .trash && (e.code == EPERM || e.code == EACCES) { srcFolder = nil }
        let srcReal = srcFolder.map { Paths.join($0.realPath, srcName) } ?? Paths.canonicalItem(from)
        let found = srcFolder.map { FileOps.identity(in: $0, srcName) } ?? FileIdentity.of(from)
        guard let current = found, current.isSameItem(expected) else {
            throw FileOps.Failure("The item at \(from) is not the one that was expected; it was left alone.")
        }
        switch rule {
        case .granted:
            guard gate.isGranted(canonical: srcReal), !ProtectedPaths.isProtectedItem(srcReal) else {
                throw FileOps.Failure("\(from) is outside the added folders or protected; it was left alone.")
            }
        case .trash:
            guard Mover.isDirectlyInTrash(srcReal) else {
                throw FileOps.Failure("\(from) is not in the Trash; it was left alone.")
            }
        }
        return Source(folder: srcFolder, name: srcName, real: srcReal, identity: current)
    }

    private func checkDestination(_ to: String, real dstReal: String, source: Source) throws {
        guard gate.isGranted(canonical: dstReal), !ProtectedPaths.isProtectedDestination(dstReal) else {
            throw FileOps.Failure("\(to) is outside the added folders or protected.")
        }
        if source.identity.isDirectory, Paths.isInside(dstReal, source.real) {
            throw FileOps.Failure("A folder cannot be moved into itself.")
        }
    }

    /// An item already at the destination is refused unless it is the source itself under another spelling.
    private func checkOccupant(_ existing: FileIdentity, at to: String, real dstReal: String, source: Source) throws {
        guard existing.isSameItem(source.identity), Paths.sameKey(source.real, dstReal) else {
            throw FileOps.Failure("\(to) already exists, and nothing is ever overwritten.")
        }
        if !Paths.sameBytes(source.real, dstReal), source.folder == nil {
            throw FileOps.Failure("\(to) already exists, and nothing is ever overwritten.")
        }
    }

    /// Read-only: every check `move` makes before it changes anything, with the same reasons, creating no
    /// folder. Undo runs it before acting and the undo preview runs it alone, so both give the same answer
    /// at the same moment (S17.1a). `move` still checks again at the syscall.
    /// Returns true when the move would be a rename on one volume (the item keeps its identity), false when
    /// it would be a verified copy to another volume.
    @discardableResult
    func preflight(from: String, to: String, expected: FileIdentity, source rule: SourceRule) throws -> Bool {
        let from = Paths.standardized(from), to = Paths.standardized(to)
        let source = try checkedSource(from, expected: expected, rule: rule)
        let (parentReal, parent, device, existingReal) = try FileOps.resolveFolder(Paths.parent(to), gate: gate)
        let dstName = Paths.lastComponent(to)
        let dstReal = Paths.join(parentReal, dstName)
        try checkDestination(to, real: dstReal, source: source)
        if let parent, let existing = FileOps.identity(in: parent, dstName) {
            try checkOccupant(existing, at: to, real: dstReal, source: source)
        }
        let sameVolume = device == source.identity.device
        try checkChangeable(source, rule: rule, intoFolder: existingReal, sameVolume: sameVolume)
        return sameVolume
    }

    /// SEC-051: the flags and permissions a move needs. The item and the folder it leaves must carry no lock
    /// or append-only flag and the folder must be writable; so must the folder it goes into (or, when that
    /// is still to be created, the folder it would be created in). A folder that changes parent also needs
    /// write access to itself; a copy to another volume needs read access to the item.
    /// The Trash folder itself is never asked (chief 08:25): inside the app sandbox it may not answer as the
    /// system would act, so a restore out of the Trash is checked only for a lock on the item, and if the
    /// system then refuses the move, undo skips it and says why.
    private func checkChangeable(_ source: Source, rule: SourceRule, intoFolder target: String, sameVolume: Bool) throws {
        let st = try FileOps.Changeable.requireUnlocked(source.real, source.name)
        let leaving = Paths.parent(source.real)
        if rule == .granted {
            let leavingStat = try FileOps.Changeable.requireUnlocked(leaving, "The folder \(leaving)")
            try FileOps.Changeable.requireWritable(leaving, "The folder \(leaving)")
            // In a folder with the sticky bit only the owner of an item (or of the folder) may move it.
            if leavingStat.st_mode & S_ISVTX != 0, st.st_uid != geteuid(), leavingStat.st_uid != geteuid() {
                throw FileOps.Failure("The folder \(leaving) is read-only, so it cannot be changed right now.")
            }
        }
        if !Paths.sameBytes(target, leaving) {
            try FileOps.Changeable.requireUnlocked(target, "The folder \(target)")
            try FileOps.Changeable.requireWritable(target, "The folder \(target)")
            // Not asked of a folder still in the Trash either: only its lock flags are (see above).
            if source.identity.isDirectory, rule == .granted { try FileOps.Changeable.requireWritable(source.real, source.name) }
        }
        // A link is copied as its text, which needs no read access to anything it may point at (AS-029).
        if !sameVolume, !source.identity.isSymlink { try FileOps.Changeable.requireReadable(source.real, source.name) }
    }

    @discardableResult
    func move(from: String, to: String, expected: FileIdentity, source rule: SourceRule) async throws -> String? {
        let checkSource = rule == .granted
        let from = Paths.standardized(from), to = Paths.standardized(to)
        let source = try checkedSource(from, expected: expected, rule: rule)
        let srcFolder = source.folder, srcName = source.name, srcReal = source.real, current = source.identity
        /// Re-checked after every journal write, right before the syscall it guards: the journal write can
        /// block (another connection holds the lock), and meanwhile the source may be swapped or its folder
        /// removed from the added folders.
        /// The one rule (chief 09:30): after the last await before an action, the grants are asked again and the
        /// exact objects are re-proved: the item by identity, and every folder handle the action goes through
        /// still at its place (R10: a folder moved out of the added folders keeps its handle).
        func requireStillAllowed(_ dstReal: String, holding folders: [FileOps.Folder?] = []) async throws {
            // The grant read is the last await; the checks after it have no suspension point
            // between them and the syscall that follows.
            if let currentGrants {
                let fresh = SafetyGate(grantedRoots: await currentGrants())
                guard (!checkSource || fresh.isGranted(canonical: srcReal)), fresh.isGranted(canonical: dstReal) else {
                    throw FileOps.Failure("\(from) is no longer inside the folders you added; it was left alone.")
                }
            }
            for folder in ([srcFolder] + folders).compactMap({ $0 }) where !folder.isStillAtItsPlace {
                throw FileOps.Failure("The folder \(folder.realPath) was moved while the step was waiting; \(from) was left alone.")
            }
            let now = srcFolder.map { FileOps.identity(in: $0, srcName) } ?? FileIdentity.of(srcReal)
            guard let now, now.isSameItem(current) else {
                throw FileOps.Failure("The item at \(from) changed just before the step; it was left alone.")
            }
        }
        func renameSource(to folder: FileOps.Folder, _ name: String) throws {
            if let srcFolder { try FileOps.renameExclusive(srcFolder, srcName, folder, name) }
            else { try FileOps.renameExclusive(path: srcReal, folder, name) }
        }

        // Folders are created only under a grant that is current at that moment (R8): when one is missing,
        // the grants are asked again right before.
        let mustCreate = (try? FileOps.resolveFolder(Paths.parent(to), gate: gate))?.folder == nil
        let creationGate = (mustCreate && currentGrants != nil) ? SafetyGate(grantedRoots: await currentGrants!()) : gate
        let (dstFolder, created) = try FileOps.openOrCreateFolder(Paths.parent(to), gate: creationGate)
        for (path, id) in created { try await onCreatedFolder(path, id) }
        let dstName = Paths.lastComponent(to)
        let dstReal = Paths.join(dstFolder.realPath, dstName)
        try checkDestination(to, real: dstReal, source: source)

        if let existing = FileOps.identity(in: dstFolder, dstName) {
            try checkOccupant(existing, at: to, real: dstReal, source: source)
            if Paths.sameBytes(srcReal, dstReal) { return nil }
            guard let srcFolder else { throw FileOps.Failure("\(to) already exists, and nothing is ever overwritten.") }
            // Same file under another case or normalization: two steps through a temporary name.
            let temp = ".squaredaway-case-\(tempTag)"
            try await onStart(Paths.join(srcFolder.realPath, temp), false)
            try await requireStillAllowed(dstReal, holding: [dstFolder])
            try FileOps.renameExclusive(srcFolder, srcName, srcFolder, temp)
            do { try FileOps.renameExclusive(srcFolder, temp, dstFolder, dstName) }
            catch { try? FileOps.renameExclusive(srcFolder, temp, srcFolder, srcName); throw error }
            return nil
        }

        if dstFolder.device == current.device {
            try await onStart(nil, false)
            try await requireStillAllowed(dstReal, holding: [dstFolder])
            try renameSource(to: dstFolder, dstName)
            return nil
        }

        // Another volume: copy into a hidden folder of our own, verify, give the copy its place, then Trash the
        // original. The folder's identity is journaled before any byte is copied into it, so recovery can prove
        // that a leftover is ours (SEC-053).
        let temp = ".squaredaway-partial-\(tempTag)"
        let tempReal = Paths.join(dstFolder.realPath, temp)
        try await onStart(tempReal, true)
        try await requireStillAllowed(dstReal, holding: [dstFolder])
        guard mkdirat(dstFolder.fd, temp, 0o700) == 0 else {
            throw FileOps.Failure("The folder for the copy could not be made in \(dstFolder.realPath): \(FileOps.errnoText()).")
        }
        guard let box = FileOps.identity(in: dstFolder, temp), box.isDirectory else { throw FileOps.Failure("The folder for the copy disappeared.") }
        /// Our own folder goes to the Trash only while it is still the folder we made.
        func discardBox() {
            if let now = FileOps.identity(in: dstFolder, temp), now.isSameItem(box) { _ = try? FileOps.trash(tempReal) }
        }
        let boxFolder: FileOps.Folder
        do {
            try await onTempCreated(box.inode)
            let fd = openat(dstFolder.fd, temp, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw FileOps.Failure("The folder for the copy could not be opened: \(FileOps.errnoText()).") }
            boxFolder = try FileOps.Folder(fd: fd)
            guard let opened = FileOps.identity(in: boxFolder), opened.isSameItem(box) else {
                throw FileOps.Failure("The folder for the copy was replaced; nothing was copied.")
            }
            try await requireStillAllowed(dstReal, holding: [dstFolder, boxFolder])
        } catch { discardBox(); throw error }
        let copyReal = Paths.join(boxFolder.realPath, dstName)
        do { try FileOps.copyVerified(from: srcReal, to: copyReal) }
        catch { discardBox(); throw error }
        guard let copy = FileOps.identity(in: boxFolder, dstName) else { discardBox(); throw FileOps.Failure("The copy disappeared.") }
        try await onCopied(copy.inode)
        // R6/R7: the journal write above was the last await. Ask again, and re-prove the copy and both folders.
        do {
            try await requireStillAllowed(dstReal, holding: [dstFolder, boxFolder])
            guard let again = FileOps.identity(in: boxFolder, dstName), again.isSameItem(copy) else {
                throw FileOps.Failure("The verified copy changed before it got its name; \(from) was left alone.")
            }
            try FileOps.renameExclusive(boxFolder, dstName, dstFolder, dstName)
        } catch { discardBox(); throw error }
        discardBox()   // now empty; it goes to the Trash like everything else (nothing is ever deleted)
        guard let still = srcFolder.map({ FileOps.identity(in: $0, srcName) }) ?? FileIdentity.of(srcReal),
              still.isSameItem(current) else {
            return "Copied and verified; the original changed during the copy and was left at \(from)."
        }
        let trashed: String?
        do { trashed = try FileOps.trash(srcReal) }
        catch { return "Copied and verified; the original could not be moved to the Trash and is still at \(from)." }
        // Not inside the catch above: the original IS in the Trash now. If its location cannot be journaled
        // the error propagates and the run stops as needsRecovery, never "still at" the old place.
        if let trashed { try await onSourceTrashed(trashed) }
        return nil
    }
}
