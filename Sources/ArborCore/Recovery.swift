import Foundation

/// Settles a step that was started but never recorded as finished (the process died mid-step). Decides
/// only from what is provably on disk, matched by the identity recorded before the step began; anything
/// it cannot prove becomes needsRecovery, which undo never acts on.
enum Recovery {
    struct Settled {
        var state: OperationLog.State
        var toPath: String? = nil
        var message: String?
        var result: FileSnapshot? = nil
        var sourceTrashPath: String? = nil
    }

    static func settle(_ e: OperationLog.Entry) -> Settled {
        guard let original = e.original else {
            return Settled(state: .skipped, message: "Interrupted before the step touched anything.")
        }
        func holds(_ path: String?, inode: UInt64? = nil) -> FileSnapshot? {
            guard let path, let snap = FileSnapshot.of(Paths.standardized(path)) else { return nil }
            if let inode { return snap.fileID == inode ? snap : nil }   // a copy lives on the other volume
            return snap.device == original.device && snap.fileID == original.inode ? snap : nil
        }
        let unproven = Settled(state: .needsRecovery,
                               message: "Interrupted mid-step; Arbor cannot prove where this item is, so undo leaves it alone.")

        switch e.kind {
        case "move", "rename":
            if e.crossVolume {
                if holds(e.fromPath) != nil {
                    // Original untouched. A finished, verified copy at the destination is ours; a partial one is not trusted.
                    if let copy = e.copyInode, let result = holds(e.toPath, inode: copy) {
                        return Settled(state: .done, message: "Copied and verified; the original is still at \(e.fromPath).", result: result)
                    }
                    if let temp = e.tempPath, FileIdentity.exists(temp) { _ = try? FileOps.trash(temp) }
                    return Settled(state: .skipped, message: "Interrupted while copying; the original was not moved.")
                }
                if let copy = e.copyInode, let result = holds(e.toPath, inode: copy) {
                    let trashed = findInTrash(original, near: e.fromPath)
                    return Settled(state: .done, result: result, sourceTrashPath: trashed)
                }
                return unproven
            }
            if let result = holds(e.toPath) { return Settled(state: .done, result: result) }
            if let temp = e.tempPath, let result = holds(temp) {
                return Settled(state: .done, toPath: temp, message: "Interrupted between the two steps of a rename; it is at \(temp).", result: result)
            }
            if holds(e.fromPath) != nil { return Settled(state: .skipped, message: "Interrupted before it moved.") }
            return unproven
        case "trash":
            if holds(e.fromPath) != nil { return Settled(state: .skipped, message: "Interrupted before it went to the Trash.") }
            if let trashed = findInTrash(original, near: e.fromPath), let result = holds(trashed) {
                return Settled(state: .done, toPath: trashed, result: result)
            }
            return unproven
        case "addTag":
            guard let tag = e.tag, let result = holds(e.fromPath) else { return unproven }
            let present = TagStore.names(Paths.standardized(e.fromPath)).contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
            if e.tagWasPresent == false, present { return Settled(state: .done, result: result) }
            return Settled(state: .skipped, message: "Interrupted; the tag was not added.")
        default:
            return unproven
        }
    }

    /// An undo step interrupted mid-way: back at the original location means it finished (undone); still
    /// where the run left it means it never ran (done, so undo can try again); anything else is unproven.
    static func settleUndo(_ e: OperationLog.Entry) -> OperationLog.State {
        func isOurs(_ path: String?) -> Bool {
            guard let path, let now = FileIdentity.of(Paths.standardized(path)) else { return false }
            if let r = e.resultIdentity, now.device == r.device, now.inode == r.fileID { return true }
            if let o = e.original, now.isSameItem(o) { return true }
            return false
        }
        if e.kind == "addTag" {
            guard isOurs(e.fromPath), let tag = e.tag else { return .needsRecovery }
            let present = TagStore.names(Paths.standardized(e.fromPath)).contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
            return present ? .done : .undone
        }
        if e.crossVolume {
            // Undo of a cross-volume move has two parts: the original comes back, then the copy goes to
            // the Trash. While the verified copy is still there, the undo is not finished (retry does it).
            let copyRemains: Bool = {
                guard let r = e.resultIdentity, let path = e.toPath, let now = FileIdentity.of(Paths.standardized(path)) else { return false }
                return now.device == r.device && now.inode == r.fileID
            }()
            if isOurs(e.fromPath) { return copyRemains ? .done : .undone }
            if copyRemains || isOurs(e.sourceTrashPath) { return .done }
            return .needsRecovery
        }
        if isOurs(e.fromPath) { return .undone }
        if isOurs(e.toPath) || isOurs(e.sourceTrashPath) { return .done }
        return .needsRecovery
    }

    /// The Trash assigns its own name on a collision, so the item is found by identity, not by name.
    static func findInTrash(_ original: FileIdentity, near path: String) -> String? {
        guard let trash = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                       appropriateFor: URL(fileURLWithPath: Paths.parent(Paths.standardized(path))),
                                                       create: false),
              let names = try? FileManager.default.contentsOfDirectory(atPath: trash.path) else { return nil }
        for name in names {
            let candidate = Paths.join(Paths.standardized(trash), name)
            if let id = FileIdentity.of(candidate), id.isSameItem(original) { return candidate }
        }
        return nil
    }
}
