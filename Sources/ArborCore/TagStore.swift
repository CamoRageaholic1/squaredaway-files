import Foundation
import Darwin

/// Finder tags, read and written as their extended attribute without following symlinks. URL resource
/// values would follow a link and tag its target, which may be outside every granted root.
enum TagStore {
    static let attribute = "com.apple.metadata:_kMDItemUserTags"

    static func isValid(_ tag: String) -> Bool {
        !tag.isEmpty && tag.utf8.count <= 255 &&
            !tag.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    /// Raw entries, each "Name" or "Name\n<color>". Nil when the attribute is unreadable or malformed.
    static func rawEntries(_ path: String) -> [String]? {
        let size = getxattr(path, attribute, nil, 0, 0, XATTR_NOFOLLOW)
        if size < 0 { return errno == ENOATTR ? [] : nil }
        guard size < 1 << 20 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(path, attribute, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        guard read >= 0 else { return nil }
        if read == 0 { return [] }
        return (try? PropertyListSerialization.propertyList(from: data.prefix(read), format: nil)) as? [String]
    }

    static func name(of entry: String) -> String {
        entry.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? entry
    }

    static func names(_ path: String) -> [String] {
        (rawEntries(path) ?? []).map(name(of:)).filter { !$0.isEmpty }
    }

    /// Appends one tag, leaving every existing entry byte-identical. Returns false if it was already there.
    static func add(_ tag: String, to path: String) throws -> Bool {
        guard var entries = rawEntries(path) else { throw TagError("the existing tags could not be read") }
        if entries.contains(where: { name(of: $0).caseInsensitiveCompare(tag) == .orderedSame }) { return false }
        entries.append(tag)
        try write(entries, to: path)
        return true
    }

    /// Removes the tag Arbor added. Returns false if it is no longer there.
    static func remove(_ tag: String, from path: String) throws -> Bool {
        guard var entries = rawEntries(path) else { throw TagError("the existing tags could not be read") }
        guard let index = entries.firstIndex(where: { name(of: $0) == tag })
                ?? entries.firstIndex(where: { name(of: $0).caseInsensitiveCompare(tag) == .orderedSame })
        else { return false }
        entries.remove(at: index)
        if entries.isEmpty {
            guard removexattr(path, attribute, XATTR_NOFOLLOW) == 0 || errno == ENOATTR else {
                throw TagError(String(cString: strerror(errno)))
            }
        } else {
            try write(entries, to: path)
        }
        return true
    }

    private static func write(_ entries: [String], to path: String) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0)
        let result = data.withUnsafeBytes { setxattr(path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
        guard result == 0 else { throw TagError(String(cString: strerror(errno))) }
    }

    struct TagError: Error, LocalizedError {
        let reason: String
        init(_ reason: String) { self.reason = reason }
        var errorDescription: String? { "Tags could not be changed: \(reason)" }
    }
}
