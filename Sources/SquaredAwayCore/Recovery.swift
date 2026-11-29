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
            // AS-051/AS-052: numbers without the volume's UUID prove nothing; such a step is never taken as untouched.
            if e.originalLacksVolume { return Settled(state: .needsRecovery, message: OperationLog.Entry.olderRecord) }
            return Settled(state: .skipped, message: "Interrupted before the step touched anything.")
        }
        let witness = Self.witness(near: e.fromPath)
        /// The item at `path` is `record`: the same volume, by its UUID, and the same inode (AS-051/AS-052). AC5: a copy
        /// is proved by ITS journaled volume and inode; a record without them (older journal, never written) proves nothing.
        func holds(_ path: String?, as record: FileIdentity?) -> FileSnapshot? {
            guard let path, let record, let snap = FileSnapshot.of(Paths.standardized(path), witness: witness),
                  snap.identity.isSameItem(record) else { return nil }
            return snap
        }
        let unproven = Settled(state: .needsRecovery,
                               message: e.crossVolume
                                   ? "Interrupted mid-step; where this item and its copy are cannot be proven (a disk may not be plugged in, or another disk is at its place, or the record is from an older version), so undo leaves it alone."
                                   : "Interrupted mid-step; where this item is cannot be proven, so undo leaves it alone.")

        switch e.kind {
        case "move", "rename":
            if e.crossVolume {
                if holds(e.fromPath, as: original) != nil {
                    // Original untouched. A finished, verified copy at the destination is ours; a partial one is not trusted.
                    let (cleanup, note) = ownCopyFolder(e, run: run)
                    if let result = holds(e.toPath, as: e.copy) {
                        // R1: done on a found copy only if the journal marks it verified.
                        guard e.copyVerified else {
                            return Settled(state: .needsRecovery, message: "Interrupted while copying; the original was not moved, and the copy at \(e.toPath ?? "its destination") was never checked, so undo leaves it alone." + note, cleanup: cleanup)
                        }
                        return Settled(state: .done, message: "Copied and verified; the original is still at \(e.fromPath)." + note,
                                       result: result, cleanup: cleanup)
                    }
                    return Settled(state: .skipped, message: "Interrupted while copying; the original was not moved." + note, cleanup: cleanup)
                }
                // R1: never settled done, and the original never counted as replaced, on an unverified copy.
                if e.copyVerified, let result = holds(e.toPath, as: e.copy) {
                    let trashed = findInTrash(original, near: e.fromPath)
                    let (cleanup, note) = ownCopyFolder(e, run: run)
                    return Settled(state: .done, message: note.isEmpty ? nil : String(note.dropFirst()), result: result,
                                   sourceTrashPath: trashed, cleanup: cleanup)
                }
                return unproven
            }
            if let result = holds(e.toPath, as: original) { return Settled(state: .done, result: result) }
            if let temp = e.tempPath, let result = holds(temp, as: original) {
                return Settled(state: .done, toPath: temp, message: "Interrupted between the two steps of a rename; it is at \(temp).", result: result)
            }
            if holds(e.fromPath, as: original) != nil { return Settled(state: .skipped, message: "Interrupted before it moved.") }
            return unproven
        case "trash":
            if holds(e.fromPath, as: original) != nil { return Settled(state: .skipped, message: "Interrupted before it went to the Trash.") }
            if let trashed = findInTrash(original, near: e.fromPath), let result = holds(trashed, as: original) {
                return Settled(state: .done, toPath: trashed, result: result)
            }
            return unproven
        case "addTag":
            guard let tag = e.tag, let result = holds(e.fromPath, as: original) else { return unproven }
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
        guard let run, let to = e.toPath, let recorded = e.temp else { return (nil, left) }
        let real = Paths.canonicalItem(spelled)
        let name = ".squaredaway-partial-\(run.uuidString.prefix(8))-\(e.id.uuidString.prefix(8))"
        let destinationFolder = Paths.canonicalFolder(Paths.parent(Paths.standardized(to)))
        guard Paths.sameBytes(Paths.lastComponent(real), name), Paths.sameBytes(Paths.parent(real), destinationFolder) else { return (nil, left) }
        // AS-051/AS-052: the folder there now is the journaled one by its volume's UUID and inode (the same disk plugged
        // in again under another number is recognised; another disk at the place is not). What goes to the choke
        // point is the identity seen now, which it proves again on its own handle.
        guard let now = FileIdentity.of(real), now.isDirectory, !now.isSymlink, now.isSameItem(recorded) else { return (nil, left) }
        let expected = now
        // What it may hold: nothing, or the one copy this step made, by volume and inode journaled for it. A regular
        // file's identity came from the descriptor that made it (AC7). A folder's or a link's did not, so it goes to
        // the Trash only if, at that moment, it is proved EMPTY (a folder) or proved EQUAL to the journal's original,
        // read at the step's from_path inside the current grants (AC8, narrowed; decided in UserFiles.trash).
        // X1: the rule is picked from the journaled kind of the original, and a record without a kind gets the strict
        // rule (.atMostCopyOf). Either way UserFiles.trash decides again from what the child IS on its own descriptor:
        // only a regular file passes on its journaled identity.
        // The copy is inside that folder, so on its volume: a record that says otherwise proves no copy.
        let contents: UserFiles.Contents
        if let copy = e.copy, copy.volume == recorded.volume, let copyVolume = copy.volume {
            let copyName = Paths.lastComponent(Paths.standardized(to))
            let copyInode = copy.inode, copyDevice = copy.device
            if let original = e.original, e.originalKind != "file" {
                let child = FileIdentity(device: copyDevice, inode: copyInode, isDirectory: original.isDirectory, isSymlink: original.isSymlink,
                                         volume: copyVolume)
                let from = Paths.canonicalItem(Paths.standardized(e.fromPath))
                contents = .atMostCopyOf(name: copyName, identity: child, source: e.fromPath, original: original,
                                         sourceIn: Mover.isDirectlyInTrash(from) ? .trash : .added)
            } else {
                contents = .atMost(name: copyName, identity: FileIdentity(device: copyDevice, inode: copyInode, isDirectory: false, isSymlink: false, volume: copyVolume))
            }
        } else {
            contents = .nothingBut([])
        }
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
    /// S3: a recorded result is trusted only if it agrees with what the journal recorded BEFORE the step: for a
    /// rename, a move on one volume, a tag or a Trash step it IS the original (they keep the item's identity); for
    /// a move to another volume it IS the journaled copy (its volume and inode). Anything else proves nothing.
    /// AS-051/AS-052: by the volume's UUID and the inode on both sides; a result or record without a volume proves nothing.
    static func provenResult(_ e: OperationLog.Entry) -> FileSnapshot? {
        guard let r = e.resultIdentity else { return nil }
        if e.crossVolume {
            guard let copy = e.copy, r.identity.isSameItem(copy) else { return nil }
            return r
        }
        guard let o = e.original, r.identity.isSameItem(o) else { return nil }
        return r
    }

    static func settleUndo(_ e: OperationLog.Entry) -> OperationLog.State {
        let witness = Self.witness(near: e.fromPath)
        func isOurs(_ path: String?) -> Bool {
            guard let path, let now = FileIdentity.of(Paths.standardized(path), witness: witness) else { return false }
            if let r = provenResult(e), now.isSameItem(r.identity) { return true }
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
                guard let r = provenResult(e), let path = e.toPath, let now = FileIdentity.of(Paths.standardized(path)) else { return false }
                return now.isSameItem(r.identity)
            }()
            // AS-051, astra 19:19: a copy that is not found is taken as gone only on the disk it was made on (by its
            // UUID). If that disk is not plugged in, or another disk is at its place, the undo stays retryable (done),
            // and the retry refuses and names the copy, never 'undone'.
            let copyUnsure = copyOnADiskAway(e) != nil
            // S3: a recorded copy that cannot be proven is not taken as gone: the undo stays uncertain and visible.
            if e.resultIdentity != nil, provenResult(e) == nil { return .needsRecovery }
            if isOurs(e.fromPath) { return copyRemains || copyUnsure ? .done : .undone }
            if copyRemains || isOurs(e.sourceTrashPath) { return .done }
            return .needsRecovery
        }
        if isOurs(e.fromPath) { return .undone }
        if isOurs(e.toPath) || isOurs(e.sourceTrashPath) { return .done }
        return .needsRecovery
    }

    /// Where the proven copy of a cross-volume step is, when the disk at its place now is not the disk it was made on
    /// (by its UUID): unplugged, or another disk there. nil when the copy's own disk is there (or there is no copy).
    static func copyOnADiskAway(_ e: OperationLog.Entry) -> String? {
        guard e.crossVolume, let r = provenResult(e), let volume = r.volume, let path = e.toPath,
              witness(near: path)?.volume != volume else { return nil }
        return path
    }

    /// astra 19:19, fable 19:37: the sentence an interrupted undo gets when its copy is on a disk that is away; the
    /// step stays to be undone (settleUndo), and this names the copy.
    /// A record without the volume's UUID says so too (an older version wrote it), never left without a reason.
    static func settleUndoNote(_ e: OperationLog.Entry) -> String? {
        if let path = copyOnADiskAway(e) {
            return "The undo stopped before it dealt with the copy this run made at \(path), which is on a disk that is not the one plugged in there now; plug that disk in and undo again to finish."
        }
        let lacksVolume = e.originalLacksVolume || (e.copyInode != nil && e.copy == nil) || (e.resultIdentity.map { $0.volume == nil } ?? false)
        return lacksVolume ? OperationLog.Entry.olderRecord : nil
    }

    /// The Trash assigns its own name on a collision, so the item is found by identity, not by name: by the volume's
    /// UUID and the inode, through the Trash folder held open (or, if it cannot be opened, a folder held on the volume
    /// the item came from).
    static func findInTrash(_ original: FileIdentity, near path: String) -> String? {
        guard let trash = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                       appropriateFor: URL(fileURLWithPath: Paths.parent(Paths.standardized(path))),
                                                       create: false),
              let names = try? FileManager.default.contentsOfDirectory(atPath: trash.path) else { return nil }
        let held = try? FileOps.Folder(fd: open(Paths.standardized(trash), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC))
        let witness = held == nil ? Self.witness(near: path) : nil
        for name in names {
            let candidate = Paths.join(Paths.standardized(trash), name)
            let id = held.map { FileOps.identity(in: $0, name) } ?? FileIdentity.of(candidate, witness: witness)
            if let id, id.isSameItem(original) { return candidate }
        }
        return nil
    }

    /// A folder held open on the volume an item of a step should be on: the nearest existing folder of the place it
    /// came from. Used to ask a Trash place, which this process may not open, which volume its item is on.
    static func witness(near path: String) -> FileOps.Folder? {
        (try? FileOps.nearestExistingFolder(Paths.parent(Paths.standardized(path))))?.0
    }
}
