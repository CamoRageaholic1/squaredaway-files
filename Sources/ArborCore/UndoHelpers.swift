import Foundation

/// Conveniences built only on the protocol's own calls.
public extension OperationUndoing {
    /// The newest run that still has something to undo: not marked undone, with at least one finished step.
    /// `lastRun()` is simply the newest run, which may be fully undone or have changed nothing (S12.6).
    /// A run's `isUndone` is true only once nothing in it is left to undo, so `undo` returning
    /// `restored == 0` with nothing skipped means exactly that (S12.5).
    func lastUndoableRun(searching limit: Int = 25) async throws -> OperationRun? {
        try await recentRuns(limit: limit).first { run in !run.isUndone && run.entries.contains { $0.outcome == .done } }
    }
}
