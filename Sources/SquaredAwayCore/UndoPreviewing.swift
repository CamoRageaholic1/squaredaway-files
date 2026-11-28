import Foundation

/// S17.1a: what `undo` would do to a run right now, for the undo confirmation.
extension OperationUndoer {
    /// Read-only advice. Takes no lease, writes nothing (not even the journal: the run is read without
    /// settling anything) and never changes a user file. Only `run.id` is used: the entries come from the
    /// journal. Each entry gets the same check `undo` makes before acting (`reversal(of:gate:view:)`), with the
    /// folders added right now; `undo` still re-checks every step when it acts. Throws `runNotFound` for an
    /// unknown or pruned id and `busy` for a run that has not finished.
    ///
    /// AS-025: undo goes last change first and each step meets the disk as the steps before it left it. So the
    /// preview walks the same order and carries forward what each step it expects to succeed will change (the
    /// item back at its old place, the place it leaves, everything inside a folder that goes back). A step
    /// counts only if it is itself unblocked, and anything the carried view cannot settle exactly is blocked:
    /// the preview may be more careful than undo, never less.
    public func undoPreview(for run: OperationRun) async throws -> UndoPreview {
        guard let stored = try await log.peekRun(id: run.id) else { throw SquaredAwayError.runNotFound(run.id) }
        guard stored.isFinished else { throw SquaredAwayError.busy }
        let gate = SafetyGate(grantedRoots: await grantedRoots())
        var view = UndoView()
        var entries: [OperationEntry] = []
        var blocked: [UUID: String] = [:]
        // The same entries, in the same order, that undo goes through: done steps are tried, steps the
        // journal could not prove are reported, anything else (skipped, failed, already undone) is not touched.
        for entry in stored.entries.reversed() {
            switch entry.state {
            case .done:
                entries.append(entry.publicEntry)
                do { view.expect(try Self.reversal(of: entry, gate: gate, view: view), undoing: entry) }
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

/// The disk as a later step of the same undo will meet it, expressed as changes to the disk as it is now
/// (AS-025). Paths are the journal's, compared byte for byte; a path that matches a changed place only under
/// another spelling (case, normalization) is `unknown`, and an unknown or freed place is never promised.
/// Empty for undo itself, which looks at the real disk after each change.
struct UndoView {
    enum Place: Equatable {
        case disk(String)   // the thing at this place then is the thing at this disk path now
        case vacated        // an earlier step takes away what is there now
        case unknown        // an earlier step changes it in a way the preview does not model
    }

    static let dependsReason = "It depends on another change in this run that cannot be checked in advance, so it cannot be promised right now."

    private enum Change {
        case moved(from: String, to: String, folder: Bool)   // a rename on one volume: identity and contents go along
        case vacated(String)                               // and everything inside it
        case unknown(String)                               // and everything inside it
    }
    private var changes: [Change] = []

    /// Where the thing at `path` will be found, undoing the expected changes newest first.
    func place(_ path: String) -> Place {
        var p = Paths.standardized(path)
        for change in changes.reversed() {
            switch change {
            case .moved(let from, let to, let folder):
                if let rest = Self.rest(of: p, under: to, folder: folder) { p = rest.isEmpty ? from : Paths.join(from, rest); continue }
                if Self.rest(of: p, under: from, folder: folder) != nil { return .vacated }
                if Self.near(p, to) || Self.near(p, from) { return .unknown }
            case .vacated(let gone):
                if Self.rest(of: p, under: gone, folder: true) != nil { return .vacated }
                if Self.near(p, gone) { return .unknown }
            case .unknown(let region):
                if Self.rest(of: p, under: region, folder: true) != nil || Self.near(p, region) { return .unknown }
            }
        }
        return .disk(p)
    }

    /// True when no expected change touches `path`: the disk now is what the step will meet.
    func isUntouched(_ path: String) -> Bool { place(path) == .disk(Paths.standardized(path)) }

    /// Records what a step the preview expects to succeed will change.
    mutating func expect(_ reversal: OperationUndoer.Reversal, undoing entry: OperationLog.Entry) {
        let back = Paths.standardized(entry.fromPath)
        switch reversal {
        case .move(_, _, let expected, _, let thenTrashCopy, let sameVolume, let recordedFrom):
            let source = Paths.standardized(recordedFrom)
            if sameVolume { changes.append(.moved(from: source, to: back, folder: expected.isDirectory)) }
            else { changes.append(.unknown(source)); changes.append(.unknown(back)) }   // a copy is a new item
            if thenTrashCopy, let copy = entry.toPath { changes.append(.vacated(Paths.standardized(copy))) }
        case .trashCopy:
            if let copy = entry.toPath { changes.append(.vacated(Paths.standardized(copy))) }
        case .removeTag:
            break
        }
    }

    /// "" when `path` is `base` byte for byte; the rest after "base/" when `base` is a folder holding it; else nil.
    private static func rest(of path: String, under base: String, folder: Bool) -> String? {
        if Paths.sameBytes(path, base) { return "" }
        guard folder else { return nil }
        let prefix = Array((base == "/" ? "/" : base + "/").utf8), bytes = Array(path.utf8)
        guard bytes.count > prefix.count, bytes.starts(with: prefix) else { return nil }
        return String(decoding: bytes[prefix.count...], as: UTF8.self)
    }

    /// The same place or inside it under another spelling.
    private static func near(_ path: String, _ base: String) -> Bool {
        Paths.sameKey(path, base) || Paths.isInside(path, base)
    }
}
