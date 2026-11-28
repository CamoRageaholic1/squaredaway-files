import Foundation
import Darwin

/// Path arithmetic shared by the planner, applier and undoer. Every safety comparison ("same item",
/// "inside", "protected", "granted") goes through here so the rules are decided in exactly one place.
enum Paths {
    /// The absolute path as the kernel interprets it, with no "." or ".." left and no trailing slash.
    /// A path without dot components keeps its spelling. Dot components are resolved in file-system
    /// order, so "alias/.." is the parent of alias's TARGET, as it is for the kernel, not the folder
    /// holding alias. Collapsing ".." as text first would check one place and act on another (AS-001).
    static func standardized(_ url: URL) -> String {
        standardized(url.path)
    }

    static func standardized(_ path: String) -> String {
        let parts = components(path)
        guard let lastDot = parts.lastIndex(where: { $0 == "." || $0 == ".." }) else {
            return "/" + parts.joined(separator: "/")
        }
        var result = resolve(parts[...lastDot]).path
        for part in parts[(lastDot + 1)...] { result = join(result, part) }
        return result
    }

    private static func components(_ path: String) -> [String] {
        path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }

    static func parent(_ path: String) -> String {
        let p = standardized(path)
        guard p != "/", let slash = p.lastIndex(of: "/") else { return "/" }
        return slash == p.startIndex ? "/" : String(p[..<slash])
    }

    static func lastComponent(_ path: String) -> String {
        let p = standardized(path)
        return p == "/" ? "/" : String(p[p.index(after: p.lastIndex(of: "/")!)...])
    }

    static func join(_ folder: String, _ name: String) -> String {
        folder == "/" ? "/" + name : folder + "/" + name
    }

    /// Byte-for-byte equality. Swift's `==` treats NFC and NFD as equal, which would hide a real rename.
    static func sameBytes(_ a: String, _ b: String) -> Bool {
        a.utf8.elementsEqual(b.utf8)
    }

    /// Comparison key with the default APFS semantics: case-insensitive and normalization-insensitive.
    /// Used for collisions and guards, where treating two spellings as one is the safe direction.
    static func key(_ path: String) -> String {
        // ASCII needs no normalization, and Unicode normalization is the costly part of this call.
        if path.utf8.allSatisfy({ $0 < 0x80 }) { return path.lowercased() }
        return path.precomposedStringWithCanonicalMapping.lowercased()
    }

    static func sameKey(_ a: String, _ b: String) -> Bool { key(a) == key(b) }

    /// `path` is strictly inside `folder` (by key).
    static func isInside(_ path: String, _ folder: String) -> Bool {
        let p = key(path), f = key(folder)
        if f == "/" { return p != "/" }
        return p.hasPrefix(f + "/")
    }

    static func isSameOrInside(_ path: String, _ folder: String) -> Bool {
        sameKey(path, folder) || isInside(path, folder)
    }

    struct Resolution: Equatable {
        var path: String
        /// False when a link along the way is dangling or loops: the kernel's target cannot be known.
        var isTrustworthy: Bool
    }

    /// Walks the components in kernel order. Each existing component is resolved with realpath (links
    /// followed, on-disk case restored) before the next "..", so ".." always steps out of a real folder.
    /// Once a component is missing, the rest is appended as the plain folders a move would create.
    static func resolve<C: Collection>(_ parts: C) -> Resolution where C.Element == String {
        let parts = Array(parts)
        // The longest prefix the kernel can resolve, found from the end: one realpath call when the whole
        // path exists (the usual case). realpath applies "." and ".." in kernel order inside that prefix.
        var k = parts.count
        var current = "/"
        while k > 0 {
            if let real = realpathString("/" + parts[0..<k].joined(separator: "/")) { current = real; break }
            k -= 1
        }
        var exists = true
        var trustworthy = true
        for part in parts[k...] {
            if part == "." { continue }
            if part == ".." {
                current = parent(current)   // `current` holds no links, so its textual parent is the real one
                exists = FileIdentity.exists(current)
                continue
            }
            let candidate = join(current, part)
            if exists, let real = realpathString(candidate) { current = real; continue }
            if exists, FileIdentity.of(candidate)?.isSymlink == true { trustworthy = false }
            current = candidate
            exists = false
        }
        return Resolution(path: current, isTrustworthy: trustworthy)
    }

    /// Where the kernel will act for a folder that may not exist yet (links resolved, on-disk case).
    static func canonicalFolder(_ path: String) -> String {
        resolve(components(path)).path
    }

    /// False when a dangling or looping link sits on the way to `folder`: fail closed on such paths.
    static func isTrustworthyFolder(_ path: String) -> Bool {
        resolve(components(path)).isTrustworthy
    }

    private static func realpathString(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Canonical location of an item without following the item itself (a symlink stays a symlink).
    static func canonicalItem(_ path: String) -> String {
        let p = standardized(path)
        return p == "/" ? "/" : join(canonicalFolder(parent(p)), lastComponent(p))
    }

    /// The user's real home folder. `NSHomeDirectory()` points into the container in a sandboxed build.
    static let realHome: String = {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return standardized(String(cString: dir)) }
        return standardized(NSHomeDirectory())
    }()
}

/// Identity of an item on disk, from lstat (never follows the last component).
struct FileIdentity: Hashable, Sendable {
    var device: Int64
    var inode: UInt64
    var isDirectory: Bool
    var isSymlink: Bool

    static func of(_ path: String) -> FileIdentity? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        let type = st.st_mode & S_IFMT
        return FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino),
                            isDirectory: type == S_IFDIR, isSymlink: type == S_IFLNK)
    }

    static func exists(_ path: String) -> Bool { of(path) != nil }

    /// Device of the nearest existing ancestor (or the path itself): the volume a new item would land on.
    static func device(ofNearestExisting path: String) -> Int64? {
        var p = Paths.standardized(path)
        while true {
            var st = stat()
            if stat(p, &st) == 0 { return Int64(st.st_dev) }
            if p == "/" { return nil }
            p = Paths.parent(p)
        }
    }
}
