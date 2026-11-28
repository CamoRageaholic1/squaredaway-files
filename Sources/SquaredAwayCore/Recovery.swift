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
        /// The engine's own leftover copy folder, to be removed through the choke point (SEC-053).
        var cleanup: Cleanup? = nil
    }

    /// A leftover that passed the path and identity proofs; containment is proved by the choke point itself,
    /// with the grants of that moment.
    struct Cleanup: Sendable {
        let temp: String              // as the journal names it, for the message
        let destinationFolder: String // canonical
        let name: String
        let identity: FileIdentity    // volume and inode journaled before the copy began
        let contents: UserFiles.Contents  // nothing, or only this step's own copy, by volume and inode (F2)
        var leftHere: String { " Something is left at \(temp); it was not removed because no folders were available to check it against." }
    }

    /// Read-only: decides the step's state from the disk and names (never removes) a leftover copy folder.
    static func settle(_ e: OperationLog.Entry, run: UUID? = nil) -> Settled {
        guard let original = e.original else {
            return Settled(state: .skipped, message: "Interrupted before the step touched anything.")
        }
        func holds(_ path: String?, inode: UInt64? = nil) -> FileSnapshot? {
            guard let path, let snap = FileSnapshot.of(Paths.standardized(path)) else { return nil }
            if let inode { return snap.fileID == inode ? snap : nil }   // a copy lives on the other volume
            return snap.device == original.device && snap.fileID == original.inode ? snap : nil
        }
        let unproven = Settled(state: .needsRecovery,
                               message: "Interrupted mid-step; where this item is cannot be proven, so undo leaves it alone.")

        switch e.kind {
        case "move", "rename":
            if e.crossVolume {
                if holds(e.fromPath) != nil {
                    // Original untouched. A finished, verified copy at the destination is ours; a partial one is not trusted.
                    let (cleanup, note) = ownCopyFolder(e, run: run)
                    if let copy = e.copyInode, let result = holds(e.toPath, inode: copy) {
                        return Settled(state: .done, message: "Copied and verified; the original is still at \(e.fromPath)." + note,
                                       result: result, cleanup: cleanup)
                    }
                    return Settled(state: .skipped, message: "Interrupted while copying; the original was not moved." + note, cleanup: cleanup)
                }
                if let copy = e.copyInode, let result = holds(e.toPath, inode: copy) {
                    let trashed = findInTrash(original, near: e.fromPath)
                    let (cleanup, note) = ownCopyFolder(e, run: run)
                    return Settled(state: .done, message: note.isEmpty ? nil : String(note.dropFirst()), result: result,
                                   sourceTrashPath: trashed, cleanup: cleanup)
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

    /// SEC-053: a leftover at the journal's temp path may be removed only when all of this holds; otherwise it is
    /// left exactly where it is and the step's message says so. (1) Inside the folders added at the moment of
    /// removal and not protected: proved by the choke point. (2) In the destination's own folder, under the
    /// engine's temporary name for this run and this step. (3) A folder whose volume and inode were journaled for
    /// this step before any byte was copied into it. Read-only: returns the candidate (or none) and a note.
    static func ownCopyFolder(_ e: OperationLog.Entry, run: UUID?) -> (Cleanup?, String) {
        guard let temp = e.tempPath else { return (nil, "") }
        let spelled = Paths.standardized(temp)
        var st = stat()
        guard lstat(spelled, &st) == 0 else { return (nil, "") }
        let left = " Something is left at \(temp); it was not removed because it cannot be proven to be this app's own unfinished copy."
        guard let run, let to = e.toPath, let inode = e.tempInode, let device = e.tempDevice else { return (nil, left) }
        let real = Paths.canonicalItem(spelled)
        let name = ".squaredaway-partial-\(run.uuidString.prefix(8))-\(e.id.uuidString.prefix(8))"
        let destinationFolder = Paths.canonicalFolder(Paths.parent(Paths.standardized(to)))
        guard Paths.sameBytes(Paths.lastComponent(real), name), Paths.sameBytes(Paths.parent(real), destinationFolder) else { return (nil, left) }
        let expected = FileIdentity(device: device, inode: inode, isDirectory: true, isSymlink: false)
        guard let now = FileIdentity.of(real), now.isDirectory, !now.isSymlink, now.isSameItem(expected) else { return (nil, left) }
        // What it may hold: nothing, or the one copy this step made, by volume and inode journaled for it.
        let contents: UserFiles.Contents = e.copyInode.map {
            .atMost(name: Paths.lastComponent(Paths.standardized(to)), identity: FileIdentity(device: device, inode: $0, isDirectory: false, isSymlink: false))
        } ?? .nothingBut([])
        return (Cleanup(temp: temp, destinationFolder: destinationFolder, name: name, identity: expected, contents: contents), "")
    }

    /// Removes a proven leftover copy folder through the choke point; returns the sentence for the step's message.
    static func removeOwnCopyFolder(_ c: Cleanup, grants: @escaping UserFiles.Grants) async -> String {
        await tryRemoveOwnCopyFolder(c, grants: grants).sentence
    }

    /// The same, saying whether it went.
    static func tryRemoveOwnCopyFolder(_ c: Cleanup, grants: @escaping UserFiles.Grants) async -> (removed: Bool, sentence: String) {
        do {
            let folder = try FileOps.openFolder(c.destinationFolder)
            try await UserFiles.trash(.init(in: folder, c.name), expected: c.identity, contents: c.contents, grants: grants)
            return (true, " The unfinished copy at \(c.temp) was moved to the Trash.")
        } catch {
            return (false, " Something is left at \(c.temp); it was not removed (\(error.localizedDescription)).")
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
