import Foundation

/// S17.1a: what `undo` would do to a run right now, for the undo confirmation.
extension OperationUndoer {
    /// Read-only advice. Takes no lease, writes nothing (not even the journal: the run is read without
    /// settling anything) and never changes a user file. Only `run.id` is used: the entries come from the
    /// journal. Each entry gets the same check `undo` makes before acting (`reversal(of:gate:)`), with the
    /// folders added right now, so the two agree at the same moment; `undo` still re-checks every step when
    /// it acts. Throws `runNotFound` for an unknown or pruned id and `busy` for a run that has not finished.
    public func undoPreview(for run: OperationRun) async throws -> UndoPreview {
        guard let stored = try await log.peekRun(id: run.id) else { throw SquaredAwayError.runNotFound(run.id) }
        guard stored.isFinished else { throw SquaredAwayError.busy }
        let gate = SafetyGate(grantedRoots: await grantedRoots())
        var entries: [OperationEntry] = []
        var blocked: [UUID: String] = [:]
        // The same entries, in the same order, that undo goes through: done steps are tried, steps the
        // journal could not prove are reported, anything else (skipped, failed, already undone) is not touched.
        for entry in stored.entries.reversed() {
            switch entry.state {
            case .done:
                entries.append(entry.publicEntry)
                do { _ = try Self.reversal(of: entry, gate: gate) }
                catch { blocked[entry.id] = error.localizedDescription }
            case .needsRecovery:
                entries.append(entry.publicEntry)
                blocked[entry.id] = Self.unprovenReason(entry)
            default:
                continue
            }
        }
        return UndoPreview(runID: stored.id, entries: entries, blocked: blocked)
    }
}
