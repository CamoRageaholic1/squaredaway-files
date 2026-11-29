import Foundation

/// PlanApplying, to the normative contract in API.swift: authority from the engine's own registry,
/// intent logged before the first change, everything re-checked before each step, kernel no-overwrite
/// renames, Trash instead of delete, one run at a time, cancellation between items.
public struct PlanApplier: PlanApplying {
    let log: OperationLog
    let registry: PlanRegistry
    let grantedRoots: @Sendable () async -> [URL]

    init(log: OperationLog, registry: PlanRegistry, grantedRoots: @escaping @Sendable () async -> [URL]) {
        self.log = log; self.registry = registry; self.grantedRoots = grantedRoots
    }

    /// Applies a preview issued by this engine's planner, once. Throws `busy` (the preview stays usable),
    /// `invalidPlan` (unknown, edited, already used or expired) or `operationLog` (nothing was changed)
    /// before any change. Otherwise returns the run: completed, cancelled (stopped between steps) or
    /// needsRecovery (the journal failed mid-run). `progress` is called before each step and at the end.
    public func apply(_ plan: Plan, progress: @escaping @Sendable (ApplyProgress) -> Void) async throws -> OperationRun {
        try ProcessPolicy.requireSafeProcess()

        // The run lease comes first: "busy" must leave the preview valid for a later try (S12.1).
        let lease = try MutationLease.acquire(in: log.folder)
        defer { lease.release() }
        // Authority: an untouched preview this engine issued, used once.
        guard let issued = registry.consume(plan.id) else {
            throw SquaredAwayError.invalidPlan(reason: "it was not made by this engine, was already used, or is too old.")
        }
        let chosen = try Self.authorizedItems(plan, issued: issued)
        let runID = UUID()
        OperationLog.setActive(runID, true)
        defer { OperationLog.setActive(runID, false) }

        let entries = chosen.enumerated().map { i, item in
            OperationLog.Entry(id: UUID(), position: i, kind: item.op.kindName, fromPath: Paths.standardized(item.op.source),
                               toPath: item.op.destination.map { Paths.standardized($0) }, tag: item.op.tag,
                               state: .pending, crossVolume: false)
        }
        // Anything an earlier, interrupted run left half-done is settled before this run changes anything.
        try await log.recoverInterrupted(grants: grantedRoots)
        // Invariant 7: the whole intent is durable before the first change. If this fails, nothing changed.
        try await log.beginRun(id: runID, date: Date(), ruleSetName: issued.name, entries: entries)

        var completion = RunCompletion.completed
        let tracker = RunTracker()
        do {
            for (i, item) in chosen.enumerated() {
                if Task.isCancelled {
                    completion = .cancelled
                    // None of these started, so they are settled together in one transaction.
                    let rest = entries[i...].map(\.id)
                    for id in rest { tracker.set(id, .skipped) }
                    try await log.finishAll(rest, .skipped, message: "Cancelled before this step.")
                    break
                }
                progress(ApplyProgress(completed: i, total: chosen.count, current: item))
                // Grants are read again for every step: a folder removed mid-run is not acted on (AS-008).
                let gate = SafetyGate(grantedRoots: await grantedRoots())
                tracker.set(entries[i].id, .started)   // until the step records otherwise, its state is unknown
                try await step(item, entry: entries[i], gate: gate, runID: runID, tracker: tracker)
            }
            try await log.finishRun(runID, completion: completion)
        } catch let error as SquaredAwayError {
            // Losing the log stops the run: nothing more may change unrecorded. The run stays findable
            // through recentRuns and is settled from the disk the next time the log is read.
            guard case .operationLog = error else { throw error }
            completion = .needsRecovery
            try? await log.finishRun(runID, completion: .needsRecovery)
        }
        progress(ApplyProgress(completed: chosen.count, total: chosen.count, current: nil))

        if let stored = try? await log.run(id: runID) {
            var run = stored.publicRun
            if completion == .needsRecovery { run.completion = .needsRecovery }
            return run
        }
        // The journal cannot even be read back: report what this process knows happened (S12.2). A step
        // that started but never recorded its end is unknown, so it reads needsRecovery, not done.
        let known = entries.map { e -> OperationEntry in
            var e = e
            let state = tracker.get(e.id) ?? .pending
            e.state = state == .started ? .needsRecovery : state
            return e.publicEntry
        }
        return OperationRun(id: runID, ruleSetName: issued.name, entries: known, completion: .needsRecovery)
    }

    /// The caller's items must be issued items, unchanged (operation, rule, issues, snapshot). Leaving
    /// some out (the user unticked them) is fine; anything added, edited or repeated rejects the whole
    /// plan. Issued order is apply order.
    static func authorizedItems(_ plan: Plan, issued: PlanRegistry.Issued) throws -> [PlanItem] {
        var seen = Set<UUID>()
        var ordered: [(Int, PlanItem)] = []
        ordered.reserveCapacity(plan.items.count)
        for item in plan.items {
            guard let seal = issued.seals[item.id], seal.matches(PlanSeal(item, position: 0)),
                  seen.insert(item.id).inserted else {
                throw SquaredAwayError.invalidPlan(reason: "it was changed after the preview.")
            }
            ordered.append((seal.position, item))
        }
        // Verified identical to what was issued, so these are the issued items, in issued order.
        return ordered.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Runs one item. Per-item problems are recorded on the entry; only a log failure throws.
    private func step(_ item: PlanItem, entry: OperationLog.Entry, gate: SafetyGate, runID: UUID, tracker: RunTracker) async throws {
        /// Records the outcome in memory first (it is what happened on disk), then in the journal.
        func finish(_ id: UUID, _ state: OperationLog.State, toPath: String? = nil, message: String? = nil,
                    result: FileSnapshot? = nil, tagWasPresent: Bool? = nil) async throws {
            tracker.set(id, state)
            try await log.finish(id, state, toPath: toPath, message: message, result: result, tagWasPresent: tagWasPresent)
        }
        let previewBlockers = item.issues.filter(\.isBlocking)
        if !previewBlockers.isEmpty {
            return try await finish(entry.id, .skipped, message: IssueText.describe(previewBlockers))
        }
        guard let expected = item.expectedSource else {
            return try await finish(entry.id, .skipped, message: "The preview did not see this item, so it was not changed.")
        }
        let verdict = gate.check(item.op, expectedSource: expected)
        if verdict.isBlocked {
            let reason = verdict.refusal ?? IssueText.describe(verdict.issues.filter(\.isBlocking))
            return try await finish(entry.id, .skipped, message: reason)
        }
        if verdict.isNoChange {
            return try await finish(entry.id, .skipped, message: "Nothing to change.", tagWasPresent: item.op.tag != nil ? true : nil)
        }
        guard let source = verdict.source else {
            return try await finish(entry.id, .skipped, message: IssueText.describe([.sourceMissing]))
        }

        do {
            switch item.op {
            case .move(let from, let to), .rename(let from, let to):
                var mover = Mover(gate: gate)
                mover.tempTag = "\(runID.uuidString.prefix(8))-\(entry.id.uuidString.prefix(8))"
                mover.currentGrants = grantedRoots
                mover.onCreatedFolder = { path, id in try await log.recordCreatedFolder(run: runID, path: path, identity: id) }
                mover.onStart = { temp, cross in
                    try await log.markStarted(entry.id, original: source.identity, tempPath: temp, crossVolume: cross)
                }
                // AS-051/AS-052: each identity is journaled with its volume's UUID, as the choke point read it.
                mover.onTempCreated = { box in try await log.recordTempIdentity(entry.id, box) }
                mover.onCopyTarget = { copy in try await log.recordCopy(entry.id, copy, verified: false) }
                mover.onCopied = { copy in try await log.recordCopy(entry.id, copy, verified: true) }
                mover.onSourceTrashed = { path in try await log.recordSourceTrash(entry.id, path: path) }
                let (note, placed) = try await mover.moveProving(from: Paths.standardized(from), to: Paths.standardized(to),
                                                                 expected: source.identity, source: .granted)
                // AC4/S1: the result recorded is the object the mover proved, or nothing: what is at the destination
                // now must be that volume and inode, else the step stays unproven and nothing found there is adopted.
                if let landed = FileSnapshot.of(Paths.standardized(to)), landed.identity.isSameItem(placed) {
                    try await finish(entry.id, .done, message: note, result: landed)
                } else {
                    try await finish(entry.id, .needsRecovery, message: [note, "Moved, but what is at \(to.path) now is not the item that was moved there, so undo leaves it alone."].compactMap { $0 }.joined(separator: " "))
                }

            case .trash:
                _ = try verifiedTarget(source, gate: gate)
                try await log.markStarted(entry.id, original: source.identity)
                // The choke point reads the grants afresh after the journal write (which can block) and re-proves
                // the item through its folder as its last step before the Trash call.
                let folder = try FileOps.openFolder(Paths.parent(source.path))
                let trashed = try await UserFiles.trash(.init(in: folder, source.diskName), expected: source.identity,
                                                        grants: grantedRoots)
                // SR-C4: the item the Trash reports must be the item that was trashed, or the record is unproven. The
                // Trash may not be opened (sandbox), so it is asked through the item's old folder, held on its volume.
                guard let trashed, let landed = FileSnapshot.of(trashed, witness: folder), landed.identity.isSameItem(source.identity) else {
                    return try await finish(entry.id, .needsRecovery, toPath: trashed,
                                                message: "Moved to the Trash, but which item is there could not be confirmed, so undo leaves it alone.")
                }
                try await finish(entry.id, .done, toPath: trashed, result: landed)

            case .addTag(_, let tag):
                _ = try verifiedTarget(source, gate: gate)
                try await log.markStarted(entry.id, original: source.identity, tagWasPresent: false)
                // The tag is written through a handle whose identity is checked at the moment of writing;
                // grants are read afresh after the journal write.
                let fresh = SafetyGate(grantedRoots: await grantedRoots())   // the last await before the change
                let target = try verifiedTarget(source, gate: fresh)
                let added = try TagStore.add(tag, to: target, expected: source.identity)
                // S2: the result recorded is the item the tag step proved by its handle, or the step stays unproven.
                guard let tagged = FileSnapshot.of(target), tagged.identity.isSameItem(source.identity) else {
                    return try await finish(entry.id, added ? .needsRecovery : .skipped,
                                            message: added ? "Tagged, but the item at \(target) is no longer the one tagged, so undo leaves it alone." : "Nothing to change.",
                                            tagWasPresent: !added)
                }
                try await finish(entry.id, added ? .done : .skipped, message: added ? nil : "Nothing to change.",
                                 result: tagged, tagWasPresent: !added)
            }
        } catch let error as UserFiles.Stranded {
            // AC3: never an ordinary failure: the item is under a temporary name, and the journal says where.
            // P1: temp_path (journaled by onStart) already names where it is, so it is listed once and Check Again
            // can settle it there; to_path keeps the step's destination.
            try await finish(entry.id, .needsRecovery, message: error.localizedDescription)
        } catch let error as SquaredAwayError {
            if case .operationLog = error { throw error }
            try await finish(entry.id, .failed, message: error.localizedDescription)
        } catch {
            try await finish(entry.id, .failed, message: error.localizedDescription)
        }
    }

    /// The item's real location, opened through its folder and re-checked right before the change.
    private func verifiedTarget(_ item: ItemInfo, gate: SafetyGate) throws -> String {
        let folder = try FileOps.openFolder(Paths.parent(item.path))
        let name = item.diskName
        let real = Paths.join(folder.realPath, name)
        guard let now = FileOps.identity(in: folder, name), now.isSameItem(item.identity) else {
            throw FileOps.Failure("The item at \(item.path) changed just before the step; it was left alone.")
        }
        guard gate.isGranted(canonical: real), !ProtectedPaths.isProtectedItem(real) else {
            throw FileOps.Failure("\(item.path) is outside the added folders or protected.")
        }
        return real
    }
}

/// What each step of the current run ended as, kept in memory beside the journal.
final class RunTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var states: [UUID: OperationLog.State] = [:]
    func set(_ id: UUID, _ state: OperationLog.State) { lock.lock(); states[id] = state; lock.unlock() }
    func get(_ id: UUID) -> OperationLog.State? { lock.lock(); defer { lock.unlock() }; return states[id] }
}

extension PlanItem.Op {
    var tag: String? { if case .addTag(_, let tag) = self { return tag } else { return nil } }
}

/// Plain-language reasons for skipped entries.
enum IssueText {
    static func describe(_ issues: [PlanItem.Issue]) -> String {
        issues.map(text).joined(separator: " ")
    }

    static func text(_ issue: PlanItem.Issue) -> String {
        switch issue {
        case .destinationExists(let url): return "\(url.path) already exists, and nothing is ever overwritten."
        case .destinationInsideSource: return "A folder cannot be moved into itself."
        case .outsideGrantedRoot: return "It is outside the folders you added."
        case .protectedPath: return "It is a protected system or home location."
        case .iCloudNotDownloaded: return "It is in iCloud and not downloaded."
        case .sourceMissing: return "It is no longer there."
        case .sourceChanged: return "It is not the item that was previewed."
        case .invalidPlan: return "The preview is no longer valid."
        case .cannotApply(let reason): return reason
        case .caseOnlyRename: return "Only the letter case changes."
        case .crossVolume: return "It moves to another disk."
        case .noChange: return "Nothing to change."
        }
    }
}
