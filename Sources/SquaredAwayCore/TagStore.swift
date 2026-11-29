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

    /// Opens the item itself for its metadata (SR-C3): only a regular file or a folder (never a link,
    /// FIFO, device or socket), canonical path, O_NOFOLLOW_ANY so no link is followed anywhere, O_NONBLOCK,
    /// and the open handle must be the expected object.
    static func openItem(_ path: String, expected: FileIdentity) throws -> Int32 {
        let real = Paths.canonicalItem(path)
        var st = stat()
        guard lstat(real, &st) == 0 else { throw TagError("\(path) is gone") }
        let type = st.st_mode & S_IFMT
        guard type == S_IFREG || type == S_IFDIR else { throw TagError("tags are only set on files and folders, not links or special files") }
        let fd = open(real, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw TagError(String(cString: strerror(errno))) }
        // AS-051/AS-052: the item is proved by its volume's UUID and its inode, both read through this descriptor.
        guard FileOps.identity(ofOpened: fd)?.isSameItem(expected) == true else {
            close(fd)
            throw TagError("\(path) changed just before the step")
        }
        // X4 (AS-054): a volume the engine cannot check is refused here too, so removing a tag at undo is refused like
        // adding one at apply. Asked on the item's FOLDER, held open (fable-review 19:00), and only for an item on that
        // folder's volume.
        guard let folder = try? FileOps.openFolder(Paths.parent(real)), FileOps.identity(ofOpened: fd)?.device == folder.device else {
            close(fd)
            throw TagError("\(path) changed just before the step")
        }
        if let refusal = FileOps.uncheckableVolume(fd: folder.fd) {
            close(fd)
            throw TagError(refusal)
        }
        return fd
    }

    private static func entries(_ fd: Int32) -> [String]? {
        let size = fgetxattr(fd, attribute, nil, 0, 0, 0)
        if size < 0 { return errno == ENOATTR ? [] : nil }
        guard size < 1 << 20 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { fgetxattr(fd, attribute, $0.baseAddress, size, 0, 0) }
        guard read >= 0 else { return nil }
        if read == 0 { return [] }
        return (try? PropertyListSerialization.propertyList(from: data.prefix(read), format: nil)) as? [String]
    }

    private static func write(_ entries: [String], to fd: Int32) throws {
        if entries.isEmpty {
            guard fremovexattr(fd, attribute, 0) == 0 || errno == ENOATTR else { throw TagError(String(cString: strerror(errno))) }
            return
        }
        let data = try PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0)
        let result = data.withUnsafeBytes { fsetxattr(fd, attribute, $0.baseAddress, $0.count, 0, 0) }
        guard result == 0 else { throw TagError(String(cString: strerror(errno))) }
    }

    /// Appends one tag, leaving every existing entry byte-identical. Returns false if it was already there.
    static func add(_ tag: String, to path: String, expected: FileIdentity) throws -> Bool {
        let fd = try openItem(path, expected: expected)
        defer { close(fd) }
        guard var list = entries(fd) else { throw TagError("the existing tags could not be read") }
        if list.contains(where: { name(of: $0).caseInsensitiveCompare(tag) == .orderedSame }) { return false }
        list.append(tag)
        try write(list, to: fd)
        return true
    }

    /// Removes the tag SquaredAway added. Returns false if it is no longer there.
    static func remove(_ tag: String, from path: String, expected: FileIdentity) throws -> Bool {
        let fd = try openItem(path, expected: expected)
        defer { close(fd) }
        guard var list = entries(fd) else { throw TagError("the existing tags could not be read") }
        guard let index = list.firstIndex(where: { name(of: $0) == tag })
                ?? list.firstIndex(where: { name(of: $0).caseInsensitiveCompare(tag) == .orderedSame })
        else { return false }
        list.remove(at: index)
        try write(list, to: fd)
        return true
    }

    /// Convenience for callers without a recorded identity (tests, tools): takes the item's identity
    /// now. The engine itself always passes the identity it checked at the step.
    static func add(_ tag: String, to path: String) throws -> Bool {
        guard let id = FileIdentity.of(Paths.canonicalItem(path)) else { throw TagError("\(path) is gone") }
        return try add(tag, to: path, expected: id)
    }

    static func remove(_ tag: String, from path: String) throws -> Bool {
        guard let id = FileIdentity.of(Paths.canonicalItem(path)) else { throw TagError("\(path) is gone") }
        return try remove(tag, from: path, expected: id)
    }

    struct TagError: Error, LocalizedError {
        let reason: String
        init(_ reason: String) { self.reason = reason }
        var errorDescription: String? { "Tags could not be changed: \(reason)" }
    }
}
