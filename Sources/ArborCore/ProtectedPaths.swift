import Foundation

/// Safety invariant 8: places that can never be a source or a destination, whatever a rule or a manual
/// plan says. Checked against both the lexical and the canonical path, so symlinks and odd spellings
/// ("/system", "/tmp/../System") cannot route around it.
enum ProtectedPaths {
    private static let home = Paths.realHome

    /// Whole trees: nothing at or inside these may be moved, renamed, tagged, trashed or created.
    static let trees: [String] = [
        "/System", "/Library", "/Applications", "/usr", "/bin", "/sbin", "/opt", "/etc", "/dev", "/cores",
        "/private/etc", "/private/var/db", "/private/var/root", "/Network",
        home + "/Library", home + "/Applications", home + "/.Trash",
    ]

    /// User documents that live inside a protected tree (iCloud Drive, File Provider clouds such as
    /// Dropbox). Items inside these are allowed; the folders themselves stay protected via `exact`.
    static let documentTrees: [String] = [
        home + "/Library/Mobile Documents",
        home + "/Library/CloudStorage",
    ]

    /// These folders themselves may not be moved, renamed, tagged or trashed. Their contents may.
    static let exact: [String] = [
        "/", "/private", "/private/var", "/private/tmp", "/private/var/folders", "/var", "/tmp",
        "/Users", "/Volumes",
        home, home + "/Desktop", home + "/Documents", home + "/Downloads", home + "/Movies",
        home + "/Music", home + "/Pictures", home + "/Public",
        home + "/Library/Mobile Documents", home + "/Library/Mobile Documents/com~apple~CloudDocs",
        home + "/Library/CloudStorage",
    ]

    /// Nothing may be dropped directly into these (a file landing in "/" or the bare home folder).
    static let noDrop: [String] = [
        "/", "/private", "/private/var", "/private/var/folders", "/var", "/Users", "/Volumes",
        home, home + "/Library/Mobile Documents", home + "/Library/CloudStorage",
    ]

    /// The item at `path` may not be touched. `path` may hold links and dot components: both the
    /// kernel-order spelling and the fully canonical location are checked, and a parent that cannot be
    /// located (dangling or looping link) fails closed.
    static func isProtectedItem(_ path: String) -> Bool {
        let spelled = Paths.standardized(path)
        if spelled != "/", !Paths.isTrustworthyFolder(Paths.parent(spelled)) { return true }
        return isProtectedItemSpelling(spelled) || isProtectedItemSpelling(Paths.canonicalItem(spelled))
    }

    /// Nothing may be created directly inside `folder`.
    static func isProtectedDropFolder(_ folder: String) -> Bool {
        let spelled = Paths.standardized(folder)
        guard Paths.isTrustworthyFolder(spelled) else { return true }
        return isProtectedDropSpelling(spelled) || isProtectedDropSpelling(Paths.canonicalFolder(spelled))
    }

    /// Destination check: the new item and the folder it lands in.
    static func isProtectedDestination(_ path: String) -> Bool {
        isProtectedItem(path) || isProtectedDropFolder(Paths.parent(path))
    }

    private static func isProtectedItemSpelling(_ p: String) -> Bool {
        if exact.contains(where: { Paths.sameKey(p, $0) }) { return true }
        if inProtectedTree(p) { return true }
        // A volume's root (or anything sitting directly in /Volumes) is a mount point, not a file.
        if Paths.sameKey(Paths.parent(p), "/Volumes") { return true }
        if let v = try? URL(fileURLWithPath: p).resourceValues(forKeys: [.isVolumeKey]).isVolume, v { return true }
        return false
    }

    private static func isProtectedDropSpelling(_ p: String) -> Bool {
        noDrop.contains(where: { Paths.sameKey(p, $0) }) || inProtectedTree(p)
    }

    private static func inProtectedTree(_ p: String) -> Bool {
        guard trees.contains(where: { Paths.isSameOrInside(p, $0) }) else { return false }
        return !documentTrees.contains(where: { Paths.isInside(p, $0) })
    }
}
