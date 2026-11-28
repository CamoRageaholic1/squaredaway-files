// DEBUG builds only: the in-memory mock engine never ships in a release build.
#if DEBUG
import Foundation
import SquaredAwayCore

enum MockError: LocalizedError {
    case missing(String)
    case exists(String)
    case notAFolder(String)
    case readOnly(String)

    var errorDescription: String? {
        switch self {
        case .missing(let p): return "Not found: \(p)"
        case .exists(let p): return "Already exists: \(p)"
        case .notAFolder(let p): return "Not a folder: \(p)"
        case .readOnly(let p): return "The mock engine never changes real files: \(p)"
        }
    }
}

/// In-memory file system behind the mock engine. Paths under `/SquaredAwayMock` are fake and
/// fully mutable. Any other path is read straight from disk, READ-ONLY, so real folders
/// added through the open panel can be browsed while the engine is still a mock.
/// Lookups are case-insensitive like a default APFS volume.
actor MockFileSystem {
    struct Entry {
        var name: String
        var kind: FileNode.Kind
        var size: Int64
        var modified: Date
        var tags: [String]
        var isPlaceholder: Bool
        var children: [String]?   // folders only: child paths
    }

    static let base = "/SquaredAwayMock"
    static let trashPath = "/SquaredAwayMock/.Trash"

    private var entries: [String: Entry] = [:]
    private var lowerIndex: [String: String] = [:]   // lowercased path -> real path

    init() {
        let seed = MockSeed.build()
        entries = seed
        for key in seed.keys { lowerIndex[key.lowercased()] = key }
    }

    static func isMock(_ path: String) -> Bool { path == base || path.hasPrefix(base + "/") }

    // MARK: Reads

    func exists(_ path: String) -> Bool {
        if Self.isMock(path) { return lowerIndex[path.lowercased()] != nil }
        return FileManager.default.fileExists(atPath: path)
    }

    func node(_ path: String) -> FileNode? {
        if Self.isMock(path) {
            guard let real = lowerIndex[path.lowercased()], let e = entries[real] else { return nil }
            return makeNode(real, e)
        }
        return DiskReader.node(for: URL(fileURLWithPath: path))
    }

    func children(of path: String) throws -> [FileNode] {
        if !Self.isMock(path) { return try DiskReader.children(of: URL(fileURLWithPath: path)) }
        guard let real = lowerIndex[path.lowercased()], let e = entries[real] else { throw MockError.missing(path) }
        guard let kids = e.children else { throw MockError.notAFolder(path) }
        return kids.compactMap { p in entries[p].map { makeNode(p, $0) } }
            .filter { !$0.url.path.hasPrefix(Self.trashPath) }
    }

    /// Every item below `path`, not descending into packages or symlinks. Depth-first, sorted.
    func walk(_ path: String) throws -> [FileNode] {
        var out: [FileNode] = []
        var stack = try children(of: path).sorted { $0.name.localizedStandardCompare($1.name) == .orderedDescending }
        while let n = stack.popLast() {
            out.append(n)
            if n.kind == .folder {
                let kids = (try? children(of: n.url.path)) ?? []
                stack.append(contentsOf: kids.sorted { $0.name.localizedStandardCompare($1.name) == .orderedDescending })
            }
        }
        return out
    }

    /// (size, isFolder) for every mock descendant. Real paths are summarized by the scanner directly.
    func descendantSizes(_ path: String) throws -> [Int64] {
        try walk(path).map { $0.kind == .folder ? 0 : ($0.size ?? 0) }
    }

    // MARK: Writes (mock paths only)

    func move(_ from: String, to: String) throws {
        guard Self.isMock(from), Self.isMock(to) else { throw MockError.readOnly(from) }
        guard let realFrom = lowerIndex[from.lowercased()], var entry = entries[realFrom] else { throw MockError.missing(from) }
        let caseOnly = from.lowercased() == to.lowercased()
        if !caseOnly, lowerIndex[to.lowercased()] != nil { throw MockError.exists(to) }
        let newParent = (to as NSString).deletingLastPathComponent
        try ensureFolder(newParent)

        // Detach from the old parent.
        let oldParent = (realFrom as NSString).deletingLastPathComponent
        entries[oldParent]?.children?.removeAll { $0 == realFrom }

        // Re-key the subtree.
        let subtree = entries.keys.filter { $0 == realFrom || $0.hasPrefix(realFrom + "/") }
        var moved: [String: Entry] = [:]
        for key in subtree {
            guard var e = entries.removeValue(forKey: key) else { continue }
            lowerIndex.removeValue(forKey: key.lowercased())
            let newKey = to + key.dropFirst(realFrom.count)
            if let kids = e.children { e.children = kids.map { to + $0.dropFirst(realFrom.count) } }
            moved[newKey] = e
        }
        entry = moved[to] ?? entry
        entry.name = (to as NSString).lastPathComponent
        entry.modified = Date()
        moved[to] = entry
        for (k, v) in moved { entries[k] = v; lowerIndex[k.lowercased()] = k }
        entries[newParent]?.children?.append(to)
    }

    func addTag(_ path: String, tag: String) throws {
        guard Self.isMock(path) else { throw MockError.readOnly(path) }
        guard let real = lowerIndex[path.lowercased()] else { throw MockError.missing(path) }
        if !(entries[real]?.tags.contains(tag) ?? true) { entries[real]?.tags.append(tag) }
    }

    func removeTag(_ path: String, tag: String) throws {
        guard let real = lowerIndex[path.lowercased()] else { throw MockError.missing(path) }
        entries[real]?.tags.removeAll { $0 == tag }
    }

    /// Moves to the mock Trash and returns the Trash location.
    func trash(_ path: String) throws -> String {
        guard Self.isMock(path) else { throw MockError.readOnly(path) }
        let name = (path as NSString).lastPathComponent
        var dest = Self.trashPath + "/" + name
        var n = 2
        while lowerIndex[dest.lowercased()] != nil {
            dest = Self.trashPath + "/" + "\((name as NSString).deletingPathExtension) \(n)"
                + ((name as NSString).pathExtension.isEmpty ? "" : "." + (name as NSString).pathExtension)
            n += 1
        }
        try move(path, to: dest)
        return dest
    }

    private func ensureFolder(_ path: String) throws {
        if let real = lowerIndex[path.lowercased()] {
            guard entries[real]?.children != nil else { throw MockError.notAFolder(path) }
            return
        }
        let parent = (path as NSString).deletingLastPathComponent
        try ensureFolder(parent)
        entries[path] = Entry(name: (path as NSString).lastPathComponent, kind: .folder, size: 0,
                              modified: Date(), tags: [], isPlaceholder: false, children: [])
        lowerIndex[path.lowercased()] = path
        entries[parent]?.children?.append(path)
    }

    private func makeNode(_ path: String, _ e: Entry) -> FileNode {
        FileNode(id: URL(fileURLWithPath: path), name: e.name, kind: e.kind,
                 size: e.kind == .folder ? nil : e.size,
                 itemCount: nil, modified: e.modified, tags: e.tags, isICloudPlaceholder: e.isPlaceholder)
    }
}

/// The fake tree the mock starts with: a messy Downloads, a Desktop, and a 50,000-file folder.
enum MockSeed {
    static func build() -> [String: MockFileSystem.Entry] {
        var e: [String: MockFileSystem.Entry] = [:]
        let now = Date()
        func day(_ d: Double) -> Date { now.addingTimeInterval(-d * 86_400) }
        func folder(_ path: String, _ age: Double = 3) {
            e[path] = .init(name: (path as NSString).lastPathComponent, kind: .folder, size: 0, modified: day(age),
                            tags: [], isPlaceholder: false, children: [])
            let parent = (path as NSString).deletingLastPathComponent
            e[parent]?.children?.append(path)
        }
        func file(_ path: String, _ size: Int64, _ age: Double, kind: FileNode.Kind = .file,
                  tags: [String] = [], placeholder: Bool = false) {
            e[path] = .init(name: (path as NSString).lastPathComponent, kind: kind, size: size, modified: day(age),
                            tags: tags, isPlaceholder: placeholder, children: nil)
            let parent = (path as NSString).deletingLastPathComponent
            e[parent]?.children?.append(path)
        }
        let b = MockFileSystem.base
        e[b] = .init(name: "SquaredAwayMock", kind: .folder, size: 0, modified: now, tags: [], isPlaceholder: false, children: [])
        folder(b + "/.Trash")
        let d = b + "/Downloads"
        folder(d, 0)
        file(d + "/Invoice-2025-03.pdf", 245_000, 400)
        file(d + "/Invoice-2026-10.pdf", 198_400, 30)
        file(d + "/Report.pdf", 1_204_000, 12)
        file(d + "/report-final.docx", 88_000, 11)
        file(d + "/notes.txt", 2_300, 2)
        file(d + "/IMG_0012.JPG", 3_400_000, 90)
        file(d + "/IMG_0013.jpg", 3_100_000, 89)
        file(d + "/Screenshot 2026-11-01 at 10.12.33.png", 880_000, 26)
        file(d + "/Screenshot 2026-11-20 at 18.40.02.png", 910_000, 7)
        file(d + "/setup-tool.dmg", 128_000_000, 200)
        file(d + "/Installer.pkg", 64_000_000, 45)
        file(d + "/Archive.zip", 22_000_000, 60, tags: ["Orange"])
        file(d + "/Demo.app", 84_000_000, 150, kind: .package)
        file(d + "/iCloud Draft.pages", 410_000, 5, placeholder: true)
        file(d + "/iCloud Scan.pdf", 1_610_000, 3, placeholder: true)          // blocked: not downloaded
        folder(d + "/Documents", 50)
        folder(d + "/Documents/PDF", 50)
        folder(d + "/Documents/PDF/2026", 50)
        file(d + "/Documents/PDF/2026/Report.pdf", 1_100_000, 50)               // blocked: destination exists
        file(d + "/latest", 0, 1, kind: .symlink)
        folder(d + "/Projects", 20)
        folder(d + "/Projects/site", 20)
        file(d + "/Projects/site/index.html", 4_200, 20)
        file(d + "/Projects/site/style.css", 1_900, 20)
        file(d + "/Projects/Site Backup.zip", 9_800_000, 40)
        folder(d + "/Projects/old", 300)
        file(d + "/Projects/old/readme.md", 1_100, 300)
        folder(d + "/Photos", 15)
        for i in 1...30 { file(d + String(format: "/Photos/DSC%04d.jpg", i), Int64(2_000_000 + i * 31_000), Double(15 + i)) }
        folder(d + "/Big Folder", 4)
        let big = d + "/Big Folder"
        var kids: [String] = []
        kids.reserveCapacity(50_000)
        for i in 1...50_000 {
            let p = big + String(format: "/log-%05d.log", i)
            e[p] = .init(name: (p as NSString).lastPathComponent, kind: .file, size: Int64(512 + (i % 97) * 40),
                         modified: day(Double(i % 365)), tags: [], isPlaceholder: false, children: nil)
            kids.append(p)
        }
        e[big]?.children = kids
        let desk = b + "/Desktop"
        folder(desk, 1)
        file(desk + "/Todo.txt", 900, 1)
        file(desk + "/Screen Recording 2026-11-02.mov", 340_000_000, 25)
        file(desk + "/Budget.numbers", 260_000, 8, tags: ["Green"])
        folder(desk + "/Sort Me", 9)
        file(desk + "/Sort Me/receipt.pdf", 120_000, 9)
        file(desk + "/Sort Me/receipt.PDF", 118_000, 9)
        return e
    }
}

/// Read-only disk access for real folders while the engine is a mock. Never writes.
enum DiskReader {
    static let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .fileSizeKey,
                                         .contentModificationDateKey, .tagNamesKey, .isUbiquitousItemKey,
                                         .ubiquitousItemDownloadingStatusKey]
    static let ignored: Set<String> = [".DS_Store", ".Trashes", ".Spotlight-V100", ".fseventsd", "Backups.backupdb", ".DocumentRevisions-V100"]

    static func children(of url: URL) throws -> [FileNode] {
        let urls = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys,
                                                               options: [.skipsHiddenFiles])
        return urls.compactMap { u in
            let name = u.lastPathComponent
            if ignored.contains(name) || name.hasPrefix("._") { return nil }
            return node(for: u)
        }
    }

    static func node(for url: URL) -> FileNode? {
        guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
        let kind: FileNode.Kind
        if v.isSymbolicLink == true { kind = .symlink }
        else if v.isPackage == true { kind = .package }
        else if v.isDirectory == true { kind = .folder }
        else { kind = .file }
        let placeholder = v.isUbiquitousItem == true && v.ubiquitousItemDownloadingStatus == .notDownloaded
        return FileNode(id: url.standardizedFileURL, name: url.lastPathComponent, kind: kind,
                        size: kind == .file ? Int64(v.fileSize ?? 0) : nil,
                        modified: v.contentModificationDate, tags: v.tagNames ?? [], isICloudPlaceholder: placeholder)
    }
}
#endif
