import Foundation

/// OperationUndoing. Works only from the engine's own stored run (entries passed in are never executed),
/// in reverse order, under the same one-run-at-a-time lease as apply. Each entry is re-checked against
/// the identity recorded when it ran, so a later replacement is never moved; nothing is overwritten;
/// each restored entry is marked undone, so a run cannot be undone twice.
public struct OperationUndoer: OperationUndoing {
    let log: OperationLog
    let grantedRoots: @Sendable () async -> [URL]

    init(log: OperationLog, grantedRoots: @escaping @Sendable () async -> [URL]) {
        self.log = log; self.grantedRoots = grantedRoots
    }

    /// The newest run in the journal, whatever its state (see `lastUndoableRun` for the newest one that
    /// still has something to undo). Reading may first settle runs an interrupted process left unfinished.
    public func lastRun() async throws -> OperationRun? {
        try await log.recoverIdle(grants: grantedRoots)
        return try await log.recentRuns(limit: 1).first?.publicRun
    }

    /// Up to `limit` runs, newest first. Runs older than the retention policy may be gone (OperationLog).
    public func recentRuns(limit: Int) async throws -> [OperationRun] {
        try await log.recoverIdle(grants: grantedRoots)
        return try await log.recentRuns(limit: limit).map(\.publicRun)
    }

    struct Skip: Error, LocalizedError {
        let reason: String
        init(_ reason: String) { self.reason = reason }
        var errorDescription: String? { reason }
    }

    /// Reverses the stored run with this id, newest step first. Only `run.id` is used: the caller's entries
    /// are never executed. Each step is re-checked against the identity it left behind, nothing is
    /// overwritten, and an entry that cannot be proven is skipped with a reason. Throws `busy` while another
    /// apply or undo runs, `runNotFound` for an unknown or pruned id.
    public func undo(_ run: OperationRun) async throws -> UndoReport {
        try ProcessPolicy.requireSafeProcess()
        let lease = try MutationLease.acquire(in: log.folder)
        defer { lease.release() }
        try await log.recoverInterrupted(grants: grantedRoots)
        guard let stored = try await log.run(id: run.id) else { throw SquaredAwayError.runNotFound(run.id) }
        guard stored.isFinished else { throw SquaredAwayError.busy }

        var restored = 0
        var skipped: [OperationEntry] = []
        for entry in stored.entries.reversed() {
            switch entry.state {
            case .done:
                // The intent to undo this step is durable before the step touches the disk (SEC-025).
                try await log.markUndoing(entry.id)
                // Grants are read after that write, so a folder removed meanwhile is not acted on (AS-008, AS-017).
                let gate = SafetyGate(grantedRoots: await grantedRoots())
                do {
                    // The same read-only check the undo preview runs, then the change (which checks again).
                    let reversal = try Self.reversal(of: entry, gate: gate)
                    try await perform(reversal, of: entry, gate: gate)
                    try await log.markUndone(entry.id)
                    restored += 1
                } catch let error as UserFiles.Stranded {
                    // AC3: the item sits under a temporary name; the journal says exactly where, and Check Again finds it.
                    // P1: undo's onStart journaled the temporary name; it is listed once, as .temporary.
                    try await log.finish(entry.id, .needsRecovery, message: error.localizedDescription)
                    skipped.append(Self.skipped(entry, error.localizedDescription))
                } catch let error as SquaredAwayError {
                    if case .operationLog = error { throw error }
                    try await log.markUndoAbandoned(entry.id)
                    skipped.append(Self.skipped(entry, error.localizedDescription))
                } catch {
                    try await log.markUndoAbandoned(entry.id)
                    skipped.append(Self.skipped(entry, error.localizedDescription))
                }
            case .needsRecovery:
                skipped.append(Self.skipped(entry, Self.unprovenReason(entry)))
            default:
                continue
            }
        }
        let removedFolders = await trashEmptyCreatedFolders(run: stored.id)
        try await log.markRunUndoneIfComplete(stored.id)
        return UndoReport(restored: restored, skipped: skipped, removedFolders: removedFolders)
    }

    private static func skipped(_ entry: OperationLog.Entry, _ reason: String) -> OperationEntry {
        var e = entry.publicEntry
        e.message = reason
        return e
    }

    /// Why an entry the journal could not prove is left alone (undo and the undo preview say the same).
    static func unprovenReason(_ entry: OperationLog.Entry) -> String {
        entry.message ?? "Where this item is cannot be proven, so it was left alone."
    }

    /// What undo does with one stored entry, decided without changing anything.
    enum Reversal {
        /// `from`/`to` are where the item is and goes on the disk as the check saw it; `recordedFrom` is the
        /// same source as the journal names it (the undo preview carries the change forward in those terms).
        case move(from: String, to: String, expected: FileIdentity, source: Mover.SourceRule, thenTrashCopy: Bool,
                  sameVolume: Bool, recordedFrom: String)
        case trashCopy   // cross-volume, the original never left: only the verified copy goes
        case removeTag(String, real: String, expected: FileIdentity)
    }

    /// THE per-entry check (S17.1a), shared by `undo` and `undoPreview` so they cannot disagree at the same
    /// moment. Read-only: opens folders to look, never creates, moves or writes anything. Throws the one
    /// sentence the user sees when the entry cannot be put back right now.
    /// `view` is what the earlier steps of the same undo will have changed by then: empty for undo itself,
    /// which looks at the real disk after each change; carried forward by the undo preview (AS-025).
    static func reversal(of entry: OperationLog.Entry, gate: SafetyGate, view: UndoView = UndoView()) throws -> Reversal {
        var mover = Mover(gate: gate)
        // Plan (g), AS-052: an item goes back only onto the disk it came from, by that disk's UUID.
        mover.requiredVolume = entry.originalVolume
        // SEC-050: every recorded path is asked "inside the added folders?" before anything looks at the
        // item there, so a tampered journal gets the same answer whether or not something exists outside.
        try requireInside(entry.fromPath, gate: gate, destination: entry.kind != "addTag")
        // AS-051/AS-052: a record without the volume's UUID proves nothing, and says so.
        if entry.originalLacksVolume { throw Skip(OperationLog.Entry.olderRecord) }
        switch entry.kind {
        case "move", "rename":
            if entry.crossVolume { return try crossVolumeReversal(entry, mover: mover, gate: gate, view: view) }
            guard let toPath = entry.toPath else { throw Skip("The record has no destination.") }
            try requireInside(toPath, gate: gate, destination: false)
            let (from, current) = try located(toPath, in: view, as: try recordedResult(entry), or: entry.original, what: "moved there")
            let to = try destination(entry.fromPath, in: view)
            let same = try mover.preflight(from: from, to: to, expected: current, source: .granted)
            return .move(from: from, to: to, expected: current, source: .granted, thenTrashCopy: false,
                         sameVolume: same, recordedFrom: toPath)

        case "trash":
            guard let original = entry.original else { throw Skip("The record has no identity for this item.") }
            // The recorded Trash place is looked at only if it is directly in a Trash folder. A Trash place
            // an earlier step of the same undo empties does not count.
            // The Trash may not be opened (sandbox): its item is asked through a folder held on the volume it came from.
            let witness = Recovery.witness(near: entry.fromPath)
            let location = entry.toPath.flatMap { isInTrash($0) && view.isUntouched($0) && FileIdentity.of(Paths.standardized($0), witness: witness)?.isSameItem(original) == true ? $0 : nil }
                ?? Recovery.findInTrash(original, near: entry.fromPath).flatMap { view.isUntouched($0) ? $0 : nil }
            guard let location, let current = FileIdentity.of(Paths.standardized(location), witness: witness), current.isSameItem(original) else {
                throw Skip("It is no longer in the Trash.")
            }
            let to = try destination(entry.fromPath, in: view)
            let same = try mover.preflight(from: location, to: to, expected: current, source: .trash)
            return .move(from: location, to: to, expected: current, source: .trash, thenTrashCopy: false,
                         sameVolume: same, recordedFrom: location)

        case "addTag":
            guard entry.tagWasPresent == false, let tag = entry.tag else {
                throw Skip("The tag was there before the run (or the record cannot show it was not), so it stays.")
            }
            let (path, current) = try located(entry.fromPath, in: view, as: try recordedResult(entry), or: entry.original, what: "tagged")
            let real = Paths.canonicalItem(path)
            // X4 (AS-054): the preview refuses what the tag writer will refuse, asked through the item's folder (X5).
            if let refusal = FileOps.uncheckableVolume(atPath: Paths.parent(real)) { throw Skip(refusal) }
            // SEC-051: changing a tag needs an unlocked item this process may write to.
            try FileOps.Changeable.requireUnlocked(real, Paths.lastComponent(real))
            try FileOps.Changeable.requireWritable(real, Paths.lastComponent(real))
            return .removeTag(tag, real: real, expected: current)

        default:
            throw Skip("A \"\(entry.kind)\" record cannot be undone by this version.")
        }
    }

    /// Cross-volume: the verified copy is at `toPath`, the original was sent to the Trash on its own volume.
    private static func crossVolumeReversal(_ entry: OperationLog.Entry, mover: Mover, gate: SafetyGate, view: UndoView) throws -> Reversal {
        guard let original = entry.original else { throw Skip("The record has no identity for the original.") }
        if let trashed = entry.sourceTrashPath, isInTrash(trashed), view.isUntouched(trashed),
           let t = FileIdentity.of(Paths.standardized(trashed), witness: Recovery.witness(near: entry.fromPath)), t.isSameItem(original) {
            try requireCopyRemovable(entry, gate: gate, view: view, originalIsBack: false)   // it ends by trashing the copy
            let to = try destination(entry.fromPath, in: view)
            let same = try mover.preflight(from: trashed, to: to, expected: t, source: .trash)
            return .move(from: trashed, to: to, expected: t, source: .trash, thenTrashCopy: true,
                         sameVolume: same, recordedFrom: trashed)
        }
        let originalHere: String
        switch view.place(entry.fromPath) {
        case .disk(let d): originalHere = d
        case .vacated: originalHere = ""
        case .unknown: throw Skip(UndoView.dependsReason)
        }
        if !originalHere.isEmpty, let here = FileIdentity.of(Paths.standardized(originalHere)), here.isSameItem(original) {
            try requireCopyRemovable(entry, gate: gate, view: view, originalIsBack: true)
            return .trashCopy
        }
        guard let toPath = entry.toPath else { throw Skip("The record has no destination.") }
        try requireInside(toPath, gate: gate, destination: false)
        let (from, copy) = try located(toPath, in: view, as: try recordedResult(entry), or: nil, what: "copied there")
        let to = try destination(entry.fromPath, in: view)
        let same = try mover.preflight(from: from, to: to, expected: copy, source: .granted)
        return .move(from: from, to: to, expected: copy, source: .granted, thenTrashCopy: false,
                     sameVolume: same, recordedFrom: toPath)
    }

    /// The verified copy a cross-volume undo sends to the Trash at the end (AS-027, AS-028). Its place is
    /// asked like every other: inside the added folders first, before anything looks at it. Then, if it is
    /// still the copy this run made, whether it may be moved: no lock on it, and its folder unlocked and
    /// writable. A copy that is gone, or is no longer ours, is not touched, as `trashCopyIfOurs` does.
    /// The whole step is refused (chief's decision pending, opus 09:2x recommends this): preview and undo then
    /// say the same, and the step stays exactly as the run left it, the copy where the run put it.
    private static func requireCopyRemovable(_ entry: OperationLog.Entry, gate: SafetyGate, view: UndoView,
                                             originalIsBack: Bool) throws {
        guard let toPath = entry.toPath, entry.resultIdentity != nil else { return }
        let whereOriginal = originalIsBack ? "The original is back" : "The original is in the Trash"
        // Containment first, from the path alone (SEC-050); only then is the record's claim about the copy used.
        do { try requireInside(toPath, gate: gate, destination: false) }
        catch {
            throw Skip("The copy this run made is at \(toPath), in a folder that is no longer added, so this change cannot be finished right now. \(whereOriginal). Add that folder again to undo it.")
        }
        guard let copy = try recordedResult(entry) else { return }
        let disk: String
        switch view.place(toPath) {
        case .disk(let d): disk = Paths.standardized(d)
        case .vacated: return
        case .unknown: throw Skip(UndoView.dependsReason)
        }
        // C1 (astra 23:59, chief 00:01), with AS-051: the copy is GONE only on ENOENT through a folder held on the disk
        // it was made on (by its UUID), confirmed by the path; a different item proved there is not the copy and is
        // left. Another disk there, or none, refuses the step; so does anything that cannot be read. A refused step
        // stays done (retryable) and names the copy, never undone.
        switch FileOps.look(disk, onVolume: copy.volume) {
        case .absent: return
        case .present(let now) where !now.isSameItem(copy.identity): return
        case .present: break
        case .away: throw Skip(copyAway(toPath, then: "\(whereOriginal). Plug that disk in to undo it."))
        case .unknown(let reason):
            throw Skip("The copy this run made at \(toPath) could not be checked (\(reason)), so this change cannot be undone right now. \(whereOriginal). Undo again once the copy can be read.")
        }
        let real = Paths.canonicalItem(disk), folder = Paths.parent(real)
        // X4 (AS-054): a copy on a volume the engine refuses is not sent to the Trash, so the whole step is refused now.
        if let refusal = FileOps.uncheckableVolume(atPath: Paths.parent(real)) {
            throw Skip("The copy this run made cannot be moved to the Trash right now (\(refusal)), so this change cannot be finished. \(whereOriginal).")
        }
        do {
            try FileOps.Changeable.requireUnlocked(real, Paths.lastComponent(real))
            try FileOps.Changeable.requireUnlocked(folder, "The folder \(folder)")
            try FileOps.Changeable.requireWritable(folder, "The folder \(folder)")
        } catch {
            throw Skip("The copy this run made cannot be moved to the Trash right now (\(error.localizedDescription)), so this change cannot be finished. \(whereOriginal).")
        }
    }

    /// AS-051 (plan (iii)): the sentence for a copy whose place is now on another disk than the one it was made on (by
    /// its UUID): that disk may not be plugged in, or another disk is at its place. The step is refused.
    private static func copyAway(_ toPath: String, then: String) -> String {
        "The copy this run made was at \(toPath), on a disk that is not the one plugged in there now, so this change cannot be undone right now. " + then
    }

    /// Where a reversal may put its item back, in terms of the disk as it is now. A place that an earlier
    /// step of the same undo frees, or that cannot be told apart from one, is not promised (AS-025).
    private static func destination(_ path: String, in view: UndoView) throws -> String {
        guard case .disk(let disk) = view.place(path) else { throw Skip(UndoView.dependsReason) }
        return disk
    }

    /// Containment of a recorded path, decided from the path alone: its canonical parent (resolved the way
    /// the kernel would) and its last name, byte-wise, against the added folders and the protected places.
    /// Nothing at the path itself is looked at, so the answer does not depend on whether anything is there.
    private static func requireInside(_ path: String, gate: SafetyGate, destination: Bool) throws {
        let real = Paths.canonicalItem(Paths.standardized(path))
        let protected = destination ? ProtectedPaths.isProtectedDestination(real) : ProtectedPaths.isProtectedItem(real)
        guard gate.isGranted(canonical: real), !protected else { throw Skip("It is outside the folders you added.") }
    }

    /// The Trash exception, also from the path alone: directly inside the Trash folder of its own volume.
    private static func isInTrash(_ path: String) -> Bool {
        Mover.isDirectlyInTrash(Paths.canonicalItem(Paths.standardized(path)))
    }

    /// Carries out a checked reversal. The mover checks again right before each syscall.
    private func perform(_ reversal: Reversal, of entry: OperationLog.Entry, gate: SafetyGate) async throws {
        var mover = Mover(gate: gate)
        mover.currentGrants = grantedRoots
        mover.requiredVolume = entry.originalVolume   // plan (g): back onto the disk it came from, asked again here
        // F4/F5: undo's own temporary names and copy folders are journaled too, so a step refused halfway always
        // says where the item is, and a leftover stays findable.
        let log = self.log
        mover.onStart = { temp, _ in if let temp { try await log.recordTemp(entry.id, path: temp) } }
        mover.onTempCreated = { box in try await log.recordTempIdentity(entry.id, box) }
        switch reversal {
        case .move(let from, let to, let expected, let source, let thenTrashCopy, _, _):
            if let note = try await mover.move(from: from, to: to, expected: expected, source: source) {
                try await log.noteOnEntry(entry.id, note)
            }
            if thenTrashCopy { try await trashCopyIfOurs(entry) }
        case .trashCopy:
            try await trashCopyIfOurs(entry)   // the original never left; only the copy goes
        case .removeTag(let tag, let real, let expected):
            _ = try TagStore.remove(tag, from: real, expected: expected)
        }
    }

    /// The verified copy goes to the Trash. If that fails the entry stays undoable (the original is
    /// already back), so the failure is reported and a later undo finishes the cleanup.
    /// Through the choke point, which reads the grants at that moment: a folder removed meanwhile keeps its copy
    /// (AS-028), and the copy is re-proved by volume and inode through its folder right before the Trash call.
    private func trashCopyIfOurs(_ entry: OperationLog.Entry) async throws {
        guard let toPath = entry.toPath, let copy = try Self.recordedResult(entry) else { return }
        // AS-051 and C1: asked again at the action, by the same rule as the preview (requireCopyRemovable). The original
        // is back by now, so a copy that cannot be read is left where it is and named, and a later undo finishes.
        let now: FileIdentity
        switch FileOps.look(Paths.standardized(toPath), onVolume: copy.volume) {
        case .absent: return
        case .present(let found) where !found.isSameItem(copy.identity): return
        case .present(let found): now = found
        case .away: throw Skip(Self.copyAway(toPath, then: "The original is back; plug that disk in and undo again to finish."))
        case .unknown(let reason):
            throw Skip("The original is back, but the copy this run made at \(toPath) could not be checked (\(reason)), so it was left there. Undo again to finish.")
        }
        let real = Paths.canonicalItem(Paths.standardized(toPath))
        do {
            let folder = try FileOps.openFolder(Paths.parent(real))
            try await UserFiles.trash(.init(in: folder, Paths.lastComponent(real)), expected: now, grants: grantedRoots)
        } catch {
            throw Skip("The original is back, but the copy at \(toPath) was left there (\(error.localizedDescription)). Undo again to finish.")
        }
    }

    /// The object at `path` must be the one the run left there.
    /// `path` is the journal's; it is looked up where `view` says that place is on the disk now.
    /// S3: the recorded result, only if it agrees with the journaled original (or, across volumes, the journaled
    /// copy); a result that disagrees is not used as a proof and the step is left alone.
    static func recordedResult(_ entry: OperationLog.Entry) throws -> FileSnapshot? {
        guard let result = entry.resultIdentity else { return nil }
        // AS-051/AS-052: a result recorded without its volume's UUID (an older version) proves nothing, and says so.
        if result.volume == nil || entry.originalLacksVolume { throw Skip(OperationLog.Entry.olderRecord) }
        // R2: a cross-volume step recorded before the copy's volume was journaled says so, not 'does not match'.
        if entry.crossVolume, entry.copy == nil {
            throw Skip("This step was recorded by an older version, which did not write down which disk its copy is on, so it cannot be proven and was left alone.")
        }
        guard let proven = Recovery.provenResult(entry) else {
            throw Skip("The record of where this item went does not match the item it was, so it was left alone.")
        }
        return proven
    }

    private static func located(_ path: String, in view: UndoView, as result: FileSnapshot?, or original: FileIdentity?,
                                what: String) throws -> (disk: String, identity: FileIdentity) {
        let spelled: String
        switch view.place(path) {
        case .disk(let d): spelled = Paths.standardized(d)
        case .vacated: throw Skip("It is no longer at \(path).")
        case .unknown: throw Skip(UndoView.dependsReason)
        }
        guard let now = FileIdentity.of(spelled) else { throw Skip("It is no longer at \(path).") }
        let matches: Bool   // AS-051/AS-052: by the volume's UUID and the inode
        if let result { matches = now.isSameItem(result.identity) }
        else if let original { matches = now.isSameItem(original) }
        else { throw Skip("The record cannot prove which item was \(what).") }
        guard matches else { throw Skip("The item at \(path) is not the one that was \(what); it was left alone.") }
        return (spelled, now)
    }

    /// Folders this run created are sent to the Trash again if they are still empty and still the same
    /// folders. Returns the ones that went, so the app can say so (UndoReport.removedFolders).
    /// Each through the choke point, with the grants of that moment (R9) and the folder re-proved by volume and
    /// inode through its parent right before the Trash call.
    private func trashEmptyCreatedFolders(run: UUID) async -> [String] {
        guard let folders = try? await log.createdFolders(run: run) else { return [] }
        var removed: [String] = []
        for folder in folders.reversed() {
            guard let record = folder.identity, let id = FileIdentity.of(folder.path), id.isDirectory, id.isSameItem(record),
                  let contents = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
                  contents.allSatisfy({ $0 == ".DS_Store" }),
                  let parent = try? FileOps.openFolder(Paths.parent(Paths.canonicalItem(folder.path)))
            else { continue }
            let place = UserFiles.Place(in: parent, Paths.lastComponent(Paths.canonicalItem(folder.path)))
            // AC2: "empty" is decided inside the choke point, after its grants read, right before the Trash call.
            if (try? await UserFiles.trash(place, expected: id, contents: .nothingBut([".DS_Store"]), grants: grantedRoots)) != nil {
                removed.append(folder.path)
            }
        }
        return removed
    }
}
