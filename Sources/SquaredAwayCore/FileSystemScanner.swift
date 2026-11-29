import Foundation
import Darwin

/// TreeScanning over the local file system. Lists one level at a time so a huge tree opens instantly,
/// never follows symlinks, never descends into packages, and never reads file contents.
public struct FileSystemScanner: TreeScanning {
    /// Stateless; safe to share between tasks.
    public init() {}

    /// The folder's direct children in Finder order, without the ignore list (.DS_Store, ._*, Time Machine).
    /// Reads metadata only (lstat and the tag attribute): never opens, downloads or follows anything. A link
    /// or a package has no children here. Throws `SquaredAwayError.notFound` if `folder` does not exist.
    public func children(of folder: URL) async throws -> [FileNode] {
        try Self.listChildren(of: folder).map(\.node)
    }

    /// Recursive size and item count, streamed about ten times a second; the last element has `isFinal`.
    /// Never follows a link, never enters a package (it counts once, with its allocated size), skips what it
    /// cannot read, and saturates instead of overflowing. Cancelling the consuming task stops the walk.
    public func summarize(_ folder: URL) -> AsyncThrowingStream<FolderSummary, Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .utility) {
                do {
                    try FolderWalker.summarize(folder) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Visible children with full metadata, in Finder order. Shared with the planner so both see the same items.
    static func listChildren(of folder: URL) throws -> [ItemInfo] {
        let path = Paths.standardized(folder)
        guard let identity = FileIdentity.of(path) else { throw SquaredAwayError.notFound(path: path) }
        // A symlinked folder is a link, not a folder: listing it would follow it.
        guard identity.isDirectory else { return [] }
        guard !ItemReader.isPackageFolder(path: path, name: Paths.lastComponent(path)) else { return [] }

        // Foundation hands the name list back autoreleased. A worker thread that never goes idle (a long
        // run, the soak) would keep every listing's names until it does, so each listing drains its own.
        return try autoreleasepool {
            let names = try FileManager.default.contentsOfDirectory(atPath: path).filter { !IgnoreList.shouldIgnore($0) }
            // AS-051/AS-052: the folder is held open once for the whole listing, so each child's inode and its volume's
            // UUID are read through one handle (one fstatat each, nothing opened per item). If it cannot be opened, each
            // item opens its own parent instead.
            let held = (try? FileOps.Folder(fd: open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)))
            // Metadata is read in parallel: each item costs an lstat and a tag-attribute read, and a folder
            // can hold 100,000 items. An item that vanishes between listing and reading is simply not shown.
            var slots = [ItemInfo?](repeating: nil, count: names.count)
            let chunk = 512
            slots.withUnsafeMutableBufferPointer { buffer in
                let out = buffer
                DispatchQueue.concurrentPerform(iterations: (names.count + chunk - 1) / chunk) { c in
                    autoreleasepool {
                        for i in (c * chunk)..<min(names.count, (c + 1) * chunk) {
                            out[i] = try? ItemReader.read(path: Paths.join(path, names[i]), name: names[i], in: held)
                        }
                    }
                }
            }
            var items = slots.compactMap { $0 }
            items.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return items
        }
    }
}

/// Recursive size and count with fts in physical mode, so no symlink is ever followed and loops cannot
/// form. The walk never enters a package (FTS_SKIP): a package counts as one item and adds its on-disk
/// size from `PackageSize`. Ordinary files add their byte size, as the tree shows them.
enum FolderWalker {
    static let yieldEvery = 2_000
    static let yieldInterval: TimeInterval = 0.1

    static func summarize(_ folder: URL, yield: (FolderSummary) -> Void) throws {
        let path = Paths.standardized(folder)
        guard let identity = FileIdentity.of(path) else { throw SquaredAwayError.notFound(path: path) }
        guard identity.isDirectory else {
            let size = identity.isSymlink ? 0 : ((try? ItemReader.read(folder))?.size ?? 0)
            yield(FolderSummary(url: folder, totalSize: size, itemCount: 1, isFinal: true))
            return
        }
        if ItemReader.isPackageFolder(path: path, name: Paths.lastComponent(path)) {
            let size = try PackageSize.allocatedBytes(path)
            yield(FolderSummary(url: folder, totalSize: size, itemCount: 1, isFinal: true))
            return
        }

        var total: Int64 = 0
        var count = 0
        var sinceYield = 0
        var lastYield = Date()

        try FTSWalk.run(path) { fts, entry, info, level in
            guard level > 0, info != FTS_DP else { return }
            let ent = entry.pointee
            guard let pathPtr = ent.fts_path else { return }
            // The name is the tail of fts_path; FTSENT's own fts_name is a flexible array a copy would cut off.
            let name = String(cString: pathPtr + (Int(ent.fts_pathlen) - Int(ent.fts_namelen)))
            if IgnoreList.shouldIgnore(name) {
                if info == FTS_D { fts_set(fts, entry, FTS_SKIP) }
                return
            }
            switch info {
            case FTS_D:
                count += 1
                let dirPath = String(cString: pathPtr)
                if ItemReader.isPackageFolder(path: dirPath, name: name) {
                    fts_set(fts, entry, FTS_SKIP)
                    total = total.saturatingAdd(try PackageSize.allocatedBytes(dirPath))
                }
            case FTS_F, FTS_DEFAULT:
                count += 1
                if let st = ent.fts_statp { total = total.saturatingAdd(Int64(st.pointee.st_size)) }
            case FTS_SL, FTS_SLNONE:
                count += 1
            default:
                break   // unreadable folders and errors are skipped, not fatal
            }
            sinceYield += 1
            if sinceYield >= yieldEvery || Date().timeIntervalSince(lastYield) >= yieldInterval {
                yield(FolderSummary(url: folder, totalSize: total, itemCount: count, isFinal: false))
                sinceYield = 0
                lastYield = Date()
            }
        }
        yield(FolderSummary(url: folder, totalSize: total, itemCount: count, isFinal: true))
    }
}

/// On-disk size of a package: allocated blocks of everything inside, from lstat metadata only. Nothing
/// inside is listed, counted, opened or followed, and sparse holes or compressed data are not inflated
/// to their logical length (AS-002).
enum PackageSize {
    static func allocatedBytes(_ path: String) throws -> Int64 {
        var total: Int64 = 0
        try FTSWalk.run(path) { _, entry, info, _ in
            guard info != FTS_DP, info != FTS_DNR, info != FTS_ERR, info != FTS_NS,
                  let st = entry.pointee.fts_statp else { return }
            let (bytes, over) = Int64(st.pointee.st_blocks).multipliedReportingOverflow(by: 512)
            total = total.saturatingAdd(over ? .max : bytes)
        }
        return total
    }
}

extension Int64 {
    /// Sizes are summed without trapping: sparse files can claim 16 PiB each, and a folder of them would
    /// overflow Int64 and crash the app on every summary (SEC-008). The total pins at Int64.max instead.
    func saturatingAdd(_ other: Int64) -> Int64 {
        let (sum, over) = addingReportingOverflow(other)
        return over ? (other < 0 ? .min : .max) : sum
    }
}

/// Thin fts loop: physical (never follows links), no chdir, cancellable between entries.
enum FTSWalk {
    static func run(_ path: String,
                    _ visit: (UnsafeMutablePointer<FTS>, UnsafeMutablePointer<FTSENT>, Int32, Int) throws -> Void) throws {
        var argv: [UnsafeMutablePointer<CChar>?] = [strdup(path), nil]
        defer { free(argv[0]) }
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR, nil) else {
            throw SquaredAwayError.notFound(path: path)
        }
        defer { fts_close(fts) }
        var seen = 0
        while let entry = fts_read(fts) {
            seen += 1
            if seen & 0xFF == 0, Task.isCancelled { throw CancellationError() }
            try visit(fts, entry, Int32(entry.pointee.fts_info), Int(entry.pointee.fts_level))
        }
        if Task.isCancelled { throw CancellationError() }
    }
}
