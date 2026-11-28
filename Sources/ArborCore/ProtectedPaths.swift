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
        return isProtectedItem(spelled: spelled, canonical: Paths.canonicalItem(spelled))
    }

    /// Same check when the caller already resolved the item (the planner, item by item).
    static func isProtectedItem(spelled: String, canonical: String) -> Bool {
        isProtectedItemSpelling(spelled) || isProtectedItemSpelling(canonical)
    }

    static func isProtectedDropFolder(spelled: String, canonical: String) -> Bool {
        isProtectedDropSpelling(spelled) || isProtectedDropSpelling(canonical)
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

    // Keys are computed once: every check runs for every planned item.
    private static let exactKeys = Set(exact.map(Paths.key))
    private static let noDropKeys = Set(noDrop.map(Paths.key))
    private static let treeKeys = trees.map(Paths.key)
    private static let documentTreeKeys = documentTrees.map(Paths.key)
    private static let volumesKey = Paths.key("/Volumes")

    private static func isProtectedItemSpelling(_ p: String) -> Bool {
        let k = Paths.key(p)
        if exactKeys.contains(k) { return true }
        if inProtectedTree(key: k) { return true }
        // A volume's root (or anything sitting directly in /Volumes) is a mount point, not a file.
        if Paths.key(Paths.parent(p)).utf8.elementsEqual(volumesKey.utf8) { return true }
        return isMountPoint(p)
    }

    private static func isProtectedDropSpelling(_ p: String) -> Bool {
        let k = Paths.key(p)
        return noDropKeys.contains(k) || inProtectedTree(key: k)
    }

    private static func inProtectedTree(key k: String) -> Bool {
        guard treeKeys.contains(where: { k.utf8.elementsEqual($0.utf8) || Paths.isKeyInside(k, $0) }) else { return false }
        return !documentTreeKeys.contains(where: { Paths.isKeyInside(k, $0) })
    }

    /// A mount point sits on a different device than its parent folder (or is "/").
    private static func isMountPoint(_ p: String) -> Bool {
        guard p != "/" else { return true }
        var st = stat(), up = stat()
        guard lstat(p, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, stat(Paths.parent(p), &up) == 0 else { return false }
        return st.st_dev != up.st_dev
    }
}
