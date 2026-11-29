import Foundation

/// O8: what became of each step the engine could not prove. Items are found only by the identity the
/// journal recorded before the step (never by name), at every place the step could have left them.
extension OperationUndoer {
    /// Read-only: changes nothing on disk and nothing in the journal.
    public func recoveryReport(for run: OperationRun) async throws -> RecoveryReport {
        guard let stored = try await log.run(id: run.id) else { throw SquaredAwayError.runNotFound(run.id) }
        return Self.report(stored, gate: SafetyGate(grantedRoots: await grantedRoots()))
    }

    /// Looks again under the run lease and settles each entry whose item is now in exactly one place, so
    /// undo can act on it. Writes only the journal; never touches a user file. Returns the new report.
    public func checkAgain(_ run: OperationRun) async throws -> RecoveryReport {
        try ProcessPolicy.requireSafeProcess()
        let lease = try MutationLease.acquire(in: log.folder)
        defer { lease.release() }
        try await log.recoverInterrupted(grants: grantedRoots)
        guard let stored = try await log.run(id: run.id) else { throw SquaredAwayError.runNotFound(run.id) }
        let uncertain = stored.entries.filter { [.needsRecovery, .pending, .started, .undoing].contains($0.state) }
        for entry in uncertain {
            // AC6: per entry, after the previous entry's awaited journal write, the grants are read again and this
            // entry's eligibility (the place found AND the place it came from) decided with them, as the last step
            // before it is recorded.
            let gate = SafetyGate(grantedRoots: await grantedRoots())
            let item = Self.item(entry, gate: gate)
            guard item.canUndoAfterCheck, item.places.count == 1 else { continue }
            switch item.places[0] {
            case .original:
                try await log.finish(entry.id, .skipped, message: "Checked again: it is still where it was; this change was not made.")
            case .destination(let path), .temporary(let path), .trash(let path):
                // R11: re-proved right before it is recorded: the snapshot written is of the original itself.
                // SEC-055: nothing is recorded at a place outside the added folders (the Trash excepted).
                guard Self.mayLook(path, inTrash: { if case .trash = item.places[0] { return true } else { return false } }(), gate: gate),
                      let original = entry.original,
                      let snapshot = FileSnapshot.of(Paths.standardized(path), witness: Recovery.witness(near: entry.fromPath)),
                      snapshot.identity.isSameItem(original) else { continue }
                try await log.finish(entry.id, .done, toPath: path, message: "Checked again: found at \(path).", result: snapshot)
            case .notFound:
                continue
            }
        }
        guard let after = try await log.run(id: run.id) else { throw SquaredAwayError.runNotFound(run.id) }
        return Self.report(after, gate: SafetyGate(grantedRoots: await grantedRoots()))
    }

    /// `gate`: the folders added right now; a place outside them is never looked at or offered (SEC-055).
    static func report(_ run: OperationLog.Run, gate: SafetyGate) -> RecoveryReport {
        let uncertain = run.entries.filter { [.needsRecovery, .pending, .started, .undoing].contains($0.state) }
        return RecoveryReport(runID: run.id, items: uncertain.map { item($0, gate: gate) })
    }

    /// SEC-055: asked from the path alone, before anything is looked at there (as undo's requireInside does):
    /// inside the added folders and not protected, or (for a Trash place) directly in a Trash folder.
    static func mayLook(_ path: String, inTrash: Bool, gate: SafetyGate) -> Bool {
        let real = Paths.canonicalItem(Paths.standardized(path))
        if inTrash { return Mover.isDirectlyInTrash(real) }
        return gate.isGranted(canonical: real) && !ProtectedPaths.isProtectedItem(real)
    }

    static func item(_ e: OperationLog.Entry, gate: SafetyGate) -> RecoveryReport.Item {
        guard let original = e.original else {
            if e.originalLacksVolume {
                return RecoveryReport.Item(id: e.id, entry: e.publicEntry, places: [.notFound],
                                           explanation: OperationLog.Entry.olderRecord, canUndoAfterCheck: false)
            }
            return RecoveryReport.Item(id: e.id, entry: e.publicEntry, places: [.notFound],
                                       explanation: "This step never recorded which item it was about, so there is nothing to look for; it did not start.",
                                       canUndoAfterCheck: false)
        }
        var outside: [String] = []
        var unchecked: [String] = []
        let witness = Recovery.witness(near: e.fromPath)
        /// Containment first, from the path alone; a place outside is remembered, never looked at.
        /// C1: a place that could not be checked (or is on another disk now) is remembered as such, never taken as a
        /// place the item is not. The Trash, which the sandbox cannot open, is still asked through the witness.
        func isOriginal(_ path: String?, inTrash: Bool = false) -> Bool {
            guard let path else { return false }
            guard mayLook(path, inTrash: inTrash, gate: gate) else {
                if !outside.contains(path) { outside.append(path) }
                return false
            }
            if inTrash {
                guard let now = FileIdentity.of(Paths.standardized(path), witness: witness) else { return false }
                return now.isSameItem(original)   // AS-051/AS-052: by the volume's UUID and the inode
            }
            switch FileOps.look(Paths.standardized(path), onVolume: original.volume) {
            case .present(let now): return now.isSameItem(original)
            case .absent: return false
            case .away:
                unchecked.append("\(path) (on a disk that is not the one plugged in there now)")
                return false
            case .unknown(let reason):
                unchecked.append("\(path) (\(reason))")
                return false
            }
        }
        var places: [RecoveryReport.Item.Place] = []
        if isOriginal(e.fromPath) { places.append(.original(e.fromPath)) }
        if e.kind != "trash", e.kind != "addTag", !e.crossVolume, let to = e.toPath, isOriginal(to) { places.append(.destination(to)) }
        if !e.crossVolume, let temp = e.tempPath, isOriginal(temp) { places.append(.temporary(temp)) }
        if e.kind == "trash", let to = e.toPath, isOriginal(to, inTrash: true) { places.append(.trash(to)) }
        if places.isEmpty, let trashed = Recovery.findInTrash(original, near: e.fromPath) { places.append(.trash(trashed)) }
        var copyNote = ""
        // AC5: a verified copy only by the copy's own journaled volume (its UUID) AND inode. Containment first (SEC-055).
        // C1: one that cannot be checked, or whose disk is away, is said to be possibly there, never left unsaid.
        if e.crossVolume, e.copyVerified, let to = e.toPath, mayLook(to, inTrash: false, gate: gate), let copy = e.copy {
            switch FileOps.look(Paths.standardized(to), onVolume: copy.volume) {
            case .present(let now) where now.isSameItem(copy): copyNote = " A verified copy is at \(to)."
            case .present, .absent: break
            case .away: copyNote = " A verified copy may be at \(to), on a disk that is not the one plugged in there now."
            case .unknown(let reason): copyNote = " A verified copy may be at \(to); it could not be checked (\(reason))."
            }
        }
        if places.isEmpty { places = [.notFound] }

        let explanation: String
        let settleable: Bool
        // The adjacent case (fable-review 12:37): Undo can only put an item back if the place it came from is
        // inside the added folders; if it is not, the sheet says so and offers nothing, so it never promises more
        // than the undo preview. Asked from the path alone, as everywhere here.
        let backTo = e.fromPath
        let canGoBack = mayLook(backTo, inTrash: false, gate: gate)
        let mustAddBack = " Undo can put it back only once the folder it came from (\(Paths.parent(Paths.standardized(backTo)))) is added again; add it, then Check Again."
        switch (places.count, places[0]) {
        case (1, .original(let p)):
            explanation = "It is still at \(p); this change was not made.\(copyNote)"
            settleable = !e.crossVolume
        case (1, .destination(let p)) where !canGoBack:
            explanation = "It is at \(p), where this change was taking it: the change was made." + mustAddBack
            settleable = false
        case (1, .destination(let p)):
            explanation = "It is at \(p), where this change was taking it: the change was made. Check Again, then Undo can put it back."
            settleable = true
        case (1, .temporary(let p)) where !canGoBack:
            explanation = "It is under a temporary name, \(p): the change stopped halfway." + mustAddBack
            settleable = false
        case (1, .temporary(let p)):
            explanation = "It is under a temporary name, \(p): the change stopped halfway. Check Again, then Undo can put it back."
            settleable = true
        case (1, .trash(let p)) where e.kind == "trash" && !canGoBack:
            explanation = "It is in the Trash at \(p)." + mustAddBack
            settleable = false
        case (1, .trash(let p)):
            explanation = e.kind == "trash"
                ? "It is in the Trash at \(p). Check Again, then Undo can put it back."
                : "It is in the Trash at \(p). Put it back from the Trash in Finder if you want it.\(copyNote)"
            settleable = e.kind == "trash"
        case (_, .notFound) where !outside.isEmpty:
            explanation = "It may be at \(outside.joined(separator: " or ")), which is not inside the folders you added, so it was not looked at. Add that folder again, then Check Again.\(copyNote)"
            settleable = false
        case (_, .notFound) where !unchecked.isEmpty:
            explanation = "It was not found in the places that could be read, but \(unchecked.joined(separator: " and ")) could not be checked, so it may be there.\(copyNote) Check Again once \(unchecked.count == 1 ? "that place" : "those places") can be read."
            settleable = false
        case (_, .notFound):
            explanation = "It is not at its old place, its new place or in the Trash (the Trash may not be readable without Full Disk Access).\(copyNote) Nothing more can be done automatically; look for it in Finder."
            settleable = false
        default:
            explanation = "The same item seems to be in more than one place, so nothing is assumed; look at the places listed.\(copyNote)"
            settleable = false
        }
        return RecoveryReport.Item(id: e.id, entry: e.publicEntry, places: places, explanation: explanation,
                                   canUndoAfterCheck: settleable)
    }
}
