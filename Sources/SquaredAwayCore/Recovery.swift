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

    /// `run` and `gate` let it remove the engine's own leftover copy folder (SEC-053); without a gate (a plain
    /// read) no user file is touched.
    static func settle(_ e: OperationLog.Entry, run: UUID? = nil, gate: SafetyGate? = nil) -> Settled {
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
                    if let copy = e.copyInode, let result = holds(e.toPath, inode: copy) {
                        return Settled(state: .done, message: "Copied and verified; the original is still at \(e.fromPath)." + removeOwnCopyFolder(e, run: run, gate: gate), result: result)
                    }
                    return Settled(state: .skipped, message: "Interrupted while copying; the original was not moved." + removeOwnCopyFolder(e, run: run, gate: gate))
                }
                if let copy = e.copyInode, let result = holds(e.toPath, inode: copy) {
                    let trashed = findInTrash(original, near: e.fromPath)
                    let note = removeOwnCopyFolder(e, run: run, gate: gate)
                    return Settled(state: .done, message: note.isEmpty ? nil : String(note.dropFirst()), result: result, sourceTrashPath: trashed)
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

    /// SEC-053: a leftover at the journal's temp path is removed only when all of this holds; otherwise it is
    /// left exactly where it is and the step's message says so. (1) Inside the folders added right now,
    /// judged from the path alone (canonical parent, last name byte-wise), and not protected. (2) In the
    /// destination's own folder, under the engine's temporary name for this run and this step. (3) A folder
    /// whose identity was journaled for this step before any byte was copied into it. Returns "" when nothing
    /// is there, else one sentence (with a leading space) saying what happened to it.
    static func removeOwnCopyFolder(_ e: OperationLog.Entry, run: UUID?, gate: SafetyGate?) -> String {
        guard let temp = e.tempPath else { return "" }
        let spelled = Paths.standardized(temp)
        var st = stat()
        guard lstat(spelled, &st) == 0 else { return "" }
        let left = " Something is left at \(temp); it was not removed because it cannot be proven to be this app's own unfinished copy."
        guard let gate, let run, let to = e.toPath, let recorded = e.tempInode else { return left }
        let real = Paths.canonicalItem(spelled)
        guard gate.isGranted(canonical: real), !ProtectedPaths.isProtectedItem(real) else { return left }
        let name = ".squaredaway-partial-\(run.uuidString.prefix(8))-\(e.id.uuidString.prefix(8))"
        let destinationFolder = Paths.canonicalFolder(Paths.parent(Paths.standardized(to)))
        guard Paths.sameBytes(Paths.lastComponent(real), name), Paths.sameBytes(Paths.parent(real), destinationFolder) else { return left }
        guard let now = FileIdentity.of(real), now.isDirectory, !now.isSymlink, now.inode == recorded,
              let folder = FileIdentity.of(destinationFolder), folder.device == now.device else { return left }
        // Asked again right before the call: the same folder, still ours.
        guard let still = FileIdentity.of(real), still.isSameItem(now) else { return left }
        if (try? FileOps.trash(real)) != nil { return " The unfinished copy at \(temp) was moved to the Trash." }
        return " The unfinished copy at \(temp) could not be moved to the Trash and is still there."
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
