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

    /// Split on the "/" BYTE, as the kernel does. Never on Characters: a name that starts with a combining
    /// mark fuses with the slash before it into one Character, so Character-based splitting would hide a
    /// real ".." from every check while the kernel still follows it (SEC-044).
    static func components(_ path: String) -> [String] {
        path.utf8.split(separator: 0x2F, omittingEmptySubsequences: true).map { String(decoding: $0, as: UTF8.self) }
    }

    static func parent(_ path: String) -> String {
        let bytes = Array(standardized(path).utf8)
        guard let slash = bytes.lastIndex(of: 0x2F), slash > 0 else { return "/" }
        return String(decoding: bytes[..<slash], as: UTF8.self)
    }

    static func lastComponent(_ path: String) -> String {
        let bytes = Array(standardized(path).utf8)
        guard bytes.count > 1, let slash = bytes.lastIndex(of: 0x2F) else { return "/" }
        return String(decoding: bytes[(slash + 1)...], as: UTF8.self)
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

    static func sameKey(_ a: String, _ b: String) -> Bool { key(a).utf8.elementsEqual(key(b).utf8) }

    /// `path` is strictly inside `folder` (by key), compared on bytes. String.hasPrefix compares grapheme
    /// clusters and misses "/a/b/\u{301}x" inside "/a/b" (SEC-040).
    static func isInside(_ path: String, _ folder: String) -> Bool {
        isKeyInside(key(path), key(folder))
    }

    /// Byte-wise "inside" on keys that are already computed.
    static func isKeyInside(_ p: String, _ f: String) -> Bool {
        if f.utf8.elementsEqual("/".utf8) { return !p.utf8.elementsEqual("/".utf8) && p.utf8.first == 0x2F }
        return p.utf8.count > f.utf8.count + 1 && p.utf8.starts(with: f.utf8) && p.utf8.dropFirst(f.utf8.count).first == 0x2F
    }

    static func hasBytePrefix(_ s: String, _ prefix: String) -> Bool { s.utf8.starts(with: prefix.utf8) }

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
    /// The number of the mount the item was seen on. Only for routing (same mount: a rename); never an identity.
    var device: Int64
    var inode: UInt64
    var isDirectory: Bool
    var isSymlink: Bool
    /// AS-051/AS-052: the UUID of the volume, read in the same observation as `inode`. With `inode` it is what makes
    /// two identities the same item (isSameItem); nil means the item proves nothing.
    var volume: UUID? = nil

    /// The identity at `path`, not following its last component, taken through ONE descriptor so the inode and the
    /// volume's UUID belong together: the parent folder's (never the item's own, which may be a pipe or a placeholder).
    /// A parent this process may not open (the Trash, inside the sandbox) is asked through `witness`, a folder held
    /// open on the volume the item should be on: lstat while that handle is held, and the item is on that volume only
    /// if its device number is the held folder's (a mounted volume's number is not handed to another while a handle
    /// on it is open), re-checked on the handle afterwards. Otherwise the identity carries no volume.
    static func of(_ path: String, witness: FileOps.Folder? = nil) -> FileIdentity? {
        guard let (st, volume) = FileOps.observe(path, witness: witness) else { return nil }
        let type = st.st_mode & S_IFMT
        return FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino),
                            isDirectory: type == S_IFDIR, isSymlink: type == S_IFLNK, volume: volume)
    }

    static func exists(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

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
