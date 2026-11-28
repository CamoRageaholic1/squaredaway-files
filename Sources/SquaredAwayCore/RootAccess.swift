import Darwin
import Foundation

// RootAccessing: the folders the user granted, kept as security-scoped bookmarks.
//
// Owner: sonnet (delegated engine file, S2). Reviewed by Opus.
//
// Contract with the rest of the engine:
// - `addRoot` is called with a URL the user picked in NSOpenPanel. The folder is canonicalized (links resolved),
//   refused when it is not a folder or sits in a protected place (invariant 8), bookmarked, stored, and access
//   is started.
// - `restoreRoots` resolves every stored bookmark, refreshes stale ones, starts access exactly once per root
//   and returns the granted folders in canonical spelling. A root that cannot be resolved right now (volume
//   offline, folder gone) is left out but its bookmark is kept, so it comes back when the volume does.
// - Start and stop are balanced: `stopAccessingAll` stops exactly what this instance started.
// - Storage: `roots.plist` in the support directory (directory 0700, file 0600, atomic replace). It holds an id,
//   the path (for display and change detection only: never authority) and the bookmark data. Removing a root
//   deletes its entry; when the last one goes the file is deleted.
// - `lastRestoreIssues()` says which saved folders the last `restoreRoots` could not bring back and why (not found
//   or disk not connected, damaged bookmark, now somewhere protected), so the app can tell the user.
// - `currentRoots()` is the set of folders access is active for right now. The planner and applier use it as
//   "current grants": a stored or caller-supplied path is never a grant by itself.

public actor RootAccess: RootAccessing {
    struct StoredRoot: Codable, Equatable {
        var id: UUID
        var path: String
        var bookmark: Data
        /// false: a plain bookmark (used only when this process cannot create security-scoped ones).
        var scoped: Bool
    }

    struct Stored: Codable {
        var version: Int
        var roots: [StoredRoot]
    }

    static let formatVersion = 1
    static let maximumRoots = 256
    static let maximumFileBytes = 4 << 20
    static let fileName = "roots.plist"

    private let supportDirectory: String
    private var filePath: String { Paths.join(supportDirectory, Self.fileName) }

    /// Roots access is active for. `started` is false when the system said access did not need starting
    /// (an unsandboxed build); only a `true` is balanced with a stop.
    private struct Active { var path: String; var started: Bool }
    private var active: [UUID: Active] = [:]
    private var restoreIssues: [RootRestoreIssue] = []

    public init(supportDirectory: URL) {
        self.supportDirectory = Paths.standardized(supportDirectory)
    }

    // MARK: RootAccessing

    public func addRoot(_ url: URL) async throws {
        guard url.isFileURL else { throw SquaredAwayError.bookmark(reason: "only folders on this Mac can be added") }
        let path = try Self.acceptableFolder(url.path)
        var stored = try load()
        if let existing = stored.roots.firstIndex(where: { Paths.sameKey($0.path, path) }) {
            // Already granted: refresh the bookmark instead of keeping two.
            let (data, scoped) = try Self.makeBookmark(path)
            stored.roots[existing].bookmark = data
            stored.roots[existing].scoped = scoped
            try save(stored)
            guard startIfNeeded(stored.roots[existing]), Self.canOpen(path) else {
                stopIfActive(stored.roots[existing].id)
                throw SquaredAwayError.bookmark(reason: "\(Paths.lastComponent(path)) cannot be opened: the app was not given access to it, or you may not read it")
            }
            return
        }
        guard stored.roots.count < Self.maximumRoots else {
            throw SquaredAwayError.bookmark(reason: "more than \(Self.maximumRoots) folders")
        }
        let (data, scoped) = try Self.makeBookmark(path)
        let root = StoredRoot(id: UUID(), path: path, bookmark: data, scoped: scoped)
        stored.roots.append(root)
        try save(stored)              // durable before access is reported as granted
        // A bookmark can be made for a folder the app is not actually allowed to open (a sandboxed app that was never
        // handed it), or may not resolve at all. Granting it would be a lie: it counts only if access really started
        // and the folder can really be opened; otherwise it is taken back.
        guard startIfNeeded(root), Self.canOpen(path) else {
            stopIfActive(root.id)
            stored.roots.removeAll { $0.id == root.id }
            try? save(stored)
            throw SquaredAwayError.bookmark(reason: "\(Paths.lastComponent(path)) cannot be opened: the app was not given access to it, or you may not read it")
        }
    }

    public func removeRoot(_ url: URL) async throws {
        let path = Paths.canonicalFolder(url.path)
        var stored = try load()
        let doomed = stored.roots.filter { Paths.sameKey($0.path, path) || Paths.sameKey($0.path, Paths.standardized(url)) }
        guard !doomed.isEmpty else { return }
        for root in doomed { stopIfActive(root.id) }     // access ends first, even if saving then fails
        stored.roots.removeAll { r in doomed.contains(where: { $0.id == r.id }) }
        try save(stored)
    }

    public func lastRestoreIssues() async -> [RootRestoreIssue] { restoreIssues }

    public func restoreRoots() async throws -> [URL] {
        restoreIssues = []
        var stored = try load()
        var granted: [URL] = []
        var seen = Set<String>()
        var changed = false
        var dropped = Set<UUID>()
        var grantedIDs = Set<UUID>()     // roots that resolved and passed the checks in THIS restore
        for index in stored.roots.indices {
            let root = stored.roots[index]
            guard let resolved = Self.resolve(root) else {
                // Offline or gone, or the bookmark is damaged: keep the entry (the disk may come back), skip it.
                restoreIssues.append(RootRestoreIssue(path: root.path,
                    reason: "It could not be found. Its disk may be disconnected, or the folder was moved or deleted."))
                continue
            }
            guard let path = try? Self.acceptableFolder(resolved.url.path) else {
                // Now a protected place or no longer a folder (SR-F2): never granted, and forgotten.
                stopIfActive(root.id)
                dropped.insert(root.id)
                changed = true
                restoreIssues.append(RootRestoreIssue(path: root.path,
                    reason: "It is now a protected place or no longer a folder, so it was removed from your folders."))
                continue
            }
            var entry = root
            // Access must be on before a stale scoped bookmark can be re-made.
            if let current = active[root.id], Paths.sameKey(current.path, path) {
                // already running for this folder: never start twice
            } else {
                activate(root.id, path: path, url: resolved.url, scoped: root.scoped)
            }
            // Access is now on (for a sandboxed app, only now). A root that cannot really be opened is not granted.
            guard Self.canOpen(path) else {
                stopIfActive(root.id)
                restoreIssues.append(RootRestoreIssue(path: root.path,
                    reason: "The app no longer has access to it. Add the folder again with Add Folder."))
                continue
            }
            grantedIDs.insert(root.id)
            if resolved.stale, let fresh = try? Self.makeBookmark(path) {
                entry.bookmark = fresh.0
                entry.scoped = fresh.1
            }
            if !Paths.sameBytes(entry.path, path) || entry.bookmark != root.bookmark || entry.scoped != root.scoped {
                entry.path = path
                stored.roots[index] = entry
                changed = true
            }
            if seen.insert(Paths.key(path)).inserted { granted.append(URL(fileURLWithPath: path, isDirectory: true)) }
        }
        // After a restore, what is active must equal what is returned. A root another instance removed, one that no
        // longer resolves, and one now protected must not keep write authority from an earlier restore (AS-013).
        for id in Array(active.keys) where !grantedIDs.contains(id) { stopIfActive(id) }
        if !dropped.isEmpty { stored.roots.removeAll { dropped.contains($0.id) } }
        if changed { try save(stored) }
        return granted
    }

    public func stopAccessingAll() async {
        for id in Array(active.keys) { stopIfActive(id) }
    }

    /// Folders access is active for right now, canonical. The engine's notion of "current grants".
    public func currentRoots() -> [URL] {
        var seen = Set<String>()
        return active.values.compactMap { a in
            seen.insert(Paths.key(a.path)).inserted ? URL(fileURLWithPath: a.path, isDirectory: true) : nil
        }.sorted { $0.path < $1.path }
    }

    // MARK: Access accounting

    /// URLs for which `startAccessingSecurityScopedResource` returned true: the ones to balance.
    private var activeURLs: [UUID: URL] = [:]

    /// True when the root is now active. A bookmark that does not resolve leaves the root INACTIVE (RA-1): the gate
    /// must never treat a root as granted without access having been started.
    @discardableResult
    private func startIfNeeded(_ root: StoredRoot) -> Bool {
        if let current = active[root.id], Paths.sameKey(current.path, root.path) { return true }
        stopIfActive(root.id)
        guard let resolved = Self.resolve(root) else { return false }
        activate(root.id, path: root.path, url: resolved.url, scoped: root.scoped)
        return true
    }

    private func activate(_ id: UUID, path: String, url: URL, scoped: Bool) {
        stopIfActive(id)
        let started = scoped ? url.startAccessingSecurityScopedResource() : false
        active[id] = Active(path: path, started: started)
        if started { activeURLs[id] = url }
    }

    private func stopIfActive(_ id: UUID) {
        if active.removeValue(forKey: id)?.started == true, let url = activeURLs.removeValue(forKey: id) {
            url.stopAccessingSecurityScopedResource()
        }
        activeURLs.removeValue(forKey: id)
    }

    /// The folder can be listed right now (read and search permission, through the sandbox as well).
    static func canOpen(_ path: String) -> Bool {
        guard access(path, R_OK | X_OK) == 0 else { return false }
        guard let dir = opendir(path) else { return false }
        closedir(dir)
        return true
    }

    // MARK: Bookmarks

    private static func makeBookmark(_ path: String) throws -> (Data, Bool) {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        if let data = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
            return (data, true)
        }
        do {
            return (try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil), false)
        } catch {
            throw SquaredAwayError.bookmark(reason: "the system could not create a bookmark for \(Paths.lastComponent(path))")
        }
    }

    private static func resolve(_ root: StoredRoot) -> (url: URL, stale: Bool)? {
        var stale = false
        // .withoutMounting: resolving a bookmark must never mount a network share (invariant 9).
        let options: URL.BookmarkResolutionOptions = root.scoped ? [.withSecurityScope, .withoutUI, .withoutMounting]
                                                                 : [.withoutUI, .withoutMounting]
        guard let url = try? URL(resolvingBookmarkData: root.bookmark, options: options, relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        return (url, stale)
    }

    // MARK: What may be a root

    /// A real folder (after links are resolved) that is not a protected place. A root is the folder whose
    /// CONTENTS are organized, so the common folders (Downloads, Desktop) are fine; "/", the home folder
    /// itself, volumes' mount points and the system trees are not.
    static func acceptableFolder(_ rawPath: String) throws -> String {
        let spelled = Paths.standardized(rawPath)
        guard Paths.isTrustworthyFolder(spelled) else {
            throw SquaredAwayError.bookmark(reason: "the folder cannot be located (a link on the way is broken)")
        }
        let path = Paths.canonicalFolder(spelled)
        var st = stat()
        guard stat(path, &st) == 0 else { throw SquaredAwayError.notFound(path: path) }
        guard st.st_mode & S_IFMT == S_IFDIR else { throw SquaredAwayError.notAFolder(path: path) }
        // SR-F1: the same check the planner uses for "nothing may be created here". It rejects "/", "/private",
        // "/var", "/Users", "/Volumes", the bare home folder and every protected tree such as ~/Library, and
        // allows ~/Downloads, folders on external volumes and iCloud Drive.
        guard !ProtectedPaths.isProtectedDropFolder(path) else {
            throw SquaredAwayError.bookmark(reason: "\(Paths.lastComponent(path)) is protected or too broad; choose a folder inside it")
        }
        return path
    }

    // MARK: Storage

    private func load() throws -> Stored {
        let data: Data?
        do { data = try PrivateFiles.readBounded(filePath, maxBytes: Self.maximumFileBytes, followLinks: false) }
        catch { throw SquaredAwayError.bookmark(reason: "the saved folder list is unreadable (\(PrivateFiles.describe(error)))") }
        guard let data else { return Stored(version: Self.formatVersion, roots: []) }
        do {
            let stored = try PropertyListDecoder().decode(Stored.self, from: data)
            guard stored.version == Self.formatVersion else { throw SquaredAwayError.unsupportedFormatVersion(stored.version) }
            guard stored.roots.count <= Self.maximumRoots else {
                throw SquaredAwayError.bookmark(reason: "the saved folder list is too long")
            }
            return stored
        } catch let e as SquaredAwayError {
            throw e
        } catch {
            throw SquaredAwayError.bookmark(reason: "the saved folder list is damaged; it was not changed")
        }
    }

    private func save(_ stored: Stored) throws {
        do {
            try PrivateFiles.ensureDirectory(supportDirectory)
            if stored.roots.isEmpty {
                try PrivateFiles.removeFile(filePath)      // nothing is kept once the last root is removed
                return
            }
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try PrivateFiles.writeAtomic(try encoder.encode(stored), to: filePath)
        } catch {
            throw SquaredAwayError.bookmark(reason: "the folder list could not be saved (\(PrivateFiles.describe(error)))")
        }
    }
}

// MARK: - Private files (shared with RuleSetStore)

/// Small, strict file helpers for the engine's own files in the support directory: owner-only modes,
/// no symlink following, bounded reads, atomic replace. Nothing here takes a name from user data.
enum PrivateFiles {
    enum Failure: Error, Equatable {
        case tooLarge
        case notRegular
        case notOwned
        case notDirectory
        case tooPermissive
        case exists
        case system(Int32)
    }

    static func describe(_ error: Error) -> String {
        switch error as? Failure {
        case .tooLarge: return "too large"
        case .notRegular: return "not a regular file"
        case .notOwned: return "not owned by you"
        case .notDirectory: return "not a folder"
        case .tooPermissive: return "writable by other users"
        case .exists: return "a file is already there"
        case .system(let code): return String(cString: strerror(code))
        case nil: return error.localizedDescription
        }
    }

    /// Creates the folder (and missing parents) when needed; the final folder is mode 0700 and must be a real
    /// folder owned by the current user (never a link).
    static func ensureDirectory(_ path: String) throws {
        var st = stat()
        if lstat(path, &st) == 0 {
            guard st.st_mode & S_IFMT == S_IFDIR else { throw Failure.notDirectory }
            guard st.st_uid == getuid() else { throw Failure.notOwned }
            // One policy with the journal (SR-D1): a folder others can WRITE to is refused, not repaired; one that
            // others can only read is tightened to 0700.
            guard st.st_mode & 0o022 == 0 else { throw Failure.tooPermissive }
            if st.st_mode & 0o077 != 0, chmod(path, 0o700) != 0 { throw Failure.system(errno) }
            return
        }
        guard errno == ENOENT else { throw Failure.system(errno) }
        let parent = Paths.parent(path)
        if parent != path, !FileManager.default.fileExists(atPath: parent) {
            do { try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true) }
            catch { throw Failure.system(EACCES) }
        }
        if mkdir(path, 0o700) != 0, errno != EEXIST { throw Failure.system(errno) }
        guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid == getuid() else { throw Failure.notDirectory }
        guard st.st_mode & 0o022 == 0 else { throw Failure.tooPermissive }
        if st.st_mode & 0o077 != 0, chmod(path, 0o700) != 0 { throw Failure.system(errno) }
    }

    /// The file's bytes, or nil when it does not exist. Opens non-blocking and checks the opened object (so a
    /// FIFO or device cannot hang or flood), and stops reading past `maxBytes` even if the file grows.
    static func readBounded(_ path: String, maxBytes: Int, followLinks: Bool) throws -> Data? {
        var flags = O_RDONLY | O_NONBLOCK | O_CLOEXEC
        if !followLinks { flags |= O_NOFOLLOW }
        let fd = open(path, flags)
        if fd < 0 {
            if errno == ENOENT { return nil }
            throw Failure.system(errno)
        }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0 else { throw Failure.system(errno) }
        guard st.st_mode & S_IFMT == S_IFREG else { throw Failure.notRegular }
        guard st.st_size <= maxBytes else { throw Failure.tooLarge }
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
            if n < 0 {
                if errno == EINTR { continue }
                throw Failure.system(errno)
            }
            if n == 0 { break }
            data.append(contentsOf: chunk[0..<n])
            if data.count > maxBytes { throw Failure.tooLarge }
        }
        return data
    }

    /// Writes `data` next to `path` (mode 0600, O_EXCL, no links followed), fsyncs, then replaces `path`
    /// atomically. A crash leaves the old file or the new one, never half of one.
    static func writeAtomic(_ data: Data, to path: String) throws {
        let temp = try writeTemp(data, besides: path, mode: 0o600)
        if rename(temp, path) != 0 {
            let code = errno
            unlink(temp)   // squaredaway:allow-delete (this call's own temp file)
            throw Failure.system(code)
        }
        syncDirectory(Paths.parent(path))
    }

    /// Like `writeAtomic` but never replaces: fails with `.exists` when anything (even a link) is at `path`.
    static func writeNew(_ data: Data, to path: String, mode: mode_t) throws {
        let temp = try writeTemp(data, besides: path, mode: mode)
        let renameExclusive: UInt32 = 0x0000_0004   // RENAME_EXCL
        if renamex_np(temp, path, renameExclusive) != 0 {
            let code = errno
            unlink(temp)   // squaredaway:allow-delete (this call's own temp file)
            throw code == EEXIST ? Failure.exists : Failure.system(code)
        }
        syncDirectory(Paths.parent(path))
    }

    static func removeFile(_ path: String) throws {
        if unlink(path) != 0, errno != ENOENT { throw Failure.system(errno) }   // squaredaway:allow-delete (the app's own files in its support folder)
    }

    private static func writeTemp(_ data: Data, besides path: String, mode: mode_t) throws -> String {
        let temp = Paths.join(Paths.parent(path), ".\(Paths.lastComponent(path)).tmp-\(UUID().uuidString)")
        let fd = open(temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode)
        guard fd >= 0 else { throw Failure.system(errno) }
        var ok = false
        defer { close(fd); if !ok { unlink(temp) } }   // squaredaway:allow-delete (this call's own temp file)
        var offset = 0
        while offset < data.count {
            let n = data.withUnsafeBytes { write(fd, $0.baseAddress!.advanced(by: offset), data.count - offset) }
            if n < 0 {
                if errno == EINTR { continue }
                throw Failure.system(errno)
            }
            offset += n
        }
        guard fchmod(fd, mode) == 0, fullSync(fd) else { throw Failure.system(errno) }
        ok = true
        return temp
    }

    private static func syncDirectory(_ path: String) {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        if fd >= 0 { _ = fullSync(fd); close(fd) }
    }

    /// `fsync` on macOS can leave data in the drive's cache; `F_FULLFSYNC` asks the drive to flush it, so a saved folder
    /// list or rule set survives a power cut (RA-3). Falls back to `fsync` where the file system cannot do it.
    private static func fullSync(_ fd: Int32) -> Bool {
        if fcntl(fd, F_FULLFSYNC) == 0 { return true }
        return fsync(fd) == 0
    }
}
