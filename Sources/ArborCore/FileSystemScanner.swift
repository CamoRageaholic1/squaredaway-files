import Foundation
import Darwin

/// TreeScanning over the local file system. Lists one level at a time so a huge tree opens instantly,
/// never follows symlinks, never descends into packages, and never reads file contents.
public struct FileSystemScanner: TreeScanning {
    public init() {}

    public func children(of folder: URL) async throws -> [FileNode] {
        try Self.listChildren(of: folder).map(\.node)
    }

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
        guard let identity = FileIdentity.of(path) else { throw ArborError.notFound(path: path) }
        // A symlinked folder is a link, not a folder: listing it would follow it.
        guard identity.isDirectory else { return [] }
        guard !ItemReader.isPackageFolder(path: path, name: Paths.lastComponent(path)) else { return [] }

        let names = try FileManager.default.contentsOfDirectory(atPath: path)
        var items: [ItemInfo] = []
        items.reserveCapacity(names.count)
        for name in names where !IgnoreList.shouldIgnore(name) {
            // An item can vanish between listing and reading; it is simply not shown.
            if let info = try? ItemReader.read(path: Paths.join(path, name), name: name) { items.append(info) }
        }
        items.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return items
    }
}

/// Recursive size and count with fts in physical mode (no symlink is ever followed, so loops cannot
/// form). Packages add their full size but count as one item.
enum FolderWalker {
    static let yieldEvery = 2_000
    static let yieldInterval: TimeInterval = 0.1

    static func summarize(_ folder: URL, yield: (FolderSummary) -> Void) throws {
        let url = folder.standardizedFileURL
        let path = Paths.standardized(folder)
        guard let identity = FileIdentity.of(path) else { throw ArborError.notFound(path: path) }
        guard identity.isDirectory else {
            let size = identity.isSymlink ? 0 : ((try? ItemReader.read(url))?.size ?? 0)
            yield(FolderSummary(url: url, totalSize: size, itemCount: 1, isFinal: true))
            return
        }
        let rootIsPackage = ItemReader.isPackageFolder(path: path, name: Paths.lastComponent(path))

        var total: Int64 = 0
        var count = 0
        var packageDepth: Int? = nil       // fts level of the package being summed, if inside one
        var sinceYield = 0
        var lastYield = Date()

        var argv: [UnsafeMutablePointer<CChar>?] = [strdup(path), nil]
        defer { free(argv[0]) }
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR, nil) else {
            throw ArborError.notFound(path: path)
        }
        defer { fts_close(fts) }

        while let entry = fts_read(fts) {
            if sinceYield & 0xFF == 0, Task.isCancelled { throw CancellationError() }
            let ent = entry.pointee
            let level = Int(ent.fts_level)
            let info = Int32(ent.fts_info)

            if level == 0 {
                if info == FTS_D && rootIsPackage { packageDepth = 0 }
                continue
            }
            if info == FTS_DP {
                if packageDepth == level { packageDepth = nil }
                continue
            }
            // The name is the tail of fts_path; FTSENT's own fts_name is a flexible array a copy would cut off.
            guard let pathPtr = ent.fts_path else { continue }
            let name = String(cString: pathPtr + (Int(ent.fts_pathlen) - Int(ent.fts_namelen)))
            if packageDepth == nil, IgnoreList.shouldIgnore(name) {
                if info == FTS_D { fts_set(fts, entry, FTS_SKIP) }
                continue
            }

            switch info {
            case FTS_D:
                if packageDepth == nil {
                    count += 1
                    if ItemReader.isPackageFolder(path: String(cString: pathPtr), name: name) { packageDepth = level }
                }
            case FTS_F, FTS_DEFAULT:
                if packageDepth == nil { count += 1 }
                if let st = ent.fts_statp { total += Int64(st.pointee.st_size) }
            case FTS_SL, FTS_SLNONE:
                if packageDepth == nil { count += 1 }
            default:
                break   // unreadable folders and errors are skipped, not fatal
            }

            sinceYield += 1
            if sinceYield >= yieldEvery || Date().timeIntervalSince(lastYield) >= yieldInterval {
                yield(FolderSummary(url: url, totalSize: total, itemCount: count, isFinal: false))
                sinceYield = 0
                lastYield = Date()
            }
        }
        if Task.isCancelled { throw CancellationError() }
        yield(FolderSummary(url: url, totalSize: total, itemCount: rootIsPackage ? 1 : count, isFinal: true))
    }
}
