import Darwin
import Foundation
import SQLite3
import Testing
@testable import SquaredAwayCore

// Undo preview (API.swift, approved 2026-11-28, S17.1a), attacked. The contract: read-only advice for the undo
// confirmation. It takes no lease, writes nothing (not even the journal), never touches a user file, resolves the
// STORED run by id (entries passed in by the caller are never used), and shares its per-entry check with undo.
// Three questions from the chief: can a preview be made to lie, can it leak a path outside the added folders, can
// it take a lock. The attackers are the two the threat model names: a caller that hands in an edited run, and
// someone who can write the app's support folder (a tampered journal).

@Suite("Undo preview, adversarial", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct UndoPreviewAdversarialTests {

    private func threeRenames(_ label: String) async throws -> (SecFixture, SquaredAwayEngine, OperationRun) {
        let f = try SecFixture(label)
        for i in 1...3 { try f.file("a\(i).txt", "content \(i)") }
        let e = try await f.live()
        let run = try await f.applyOps(e, (1...3).map {
            .rename(from: f.root.appendingPathComponent("a\($0).txt"), to: f.root.appendingPathComponent("b\($0).txt"))
        })
        try #require(run.entries.count == 3 && run.entries.allSatisfy { $0.outcome == .done }, "fixture run did not complete: \(run.entries.map(\.outcome))")
        return (f, e, run)
    }

    /// The user's files only (the added folder and the never-added folder next to it), not the app's own journal
    /// files: SQLite may touch its shared-memory file on a pure read, and that is not a change to anything of the user's.
    private func userFiles(_ f: SecFixture) throws -> [String: SecEntry] {
        var all: [String: SecEntry] = [:]
        for (key, value) in try f.snapshot(f.root) { all["root/" + key] = value }
        if f.exists(f.outside) { for (key, value) in try f.snapshot(f.outside) { all["outside/" + key] = value } }
        return all
    }

    private func same(_ a: OperationEntry, _ b: OperationEntry) -> Bool {
        a.id == b.id && a.kind == b.kind && a.fromPath == b.fromPath && a.toPath == b.toPath && a.tag == b.tag
    }

    /// Every logical row of the journal, in a fixed order, read through a separate read-only connection.
    private func journalRows(_ f: SecFixture) throws -> String {
        let db = try #require(sqliteFiles(in: f.support).first)
        let probe = try #require(SQLiteProbe(db.path, readOnly: true))
        let runs = probe.scalar("SELECT group_concat(id || '|' || completion, ';') FROM (SELECT * FROM runs ORDER BY id)") ?? "no runs"
        let entries = probe.scalar("SELECT group_concat(id || '|' || state || '|' || coalesce(message,'') || '|' || from_path || '|' || coalesce(to_path,''), ';') " +
                                   "FROM (SELECT * FROM entries ORDER BY id)") ?? "no entries"
        return runs + "\n" + entries
    }

    // 1. A caller that lies: the preview must describe the STORED run, in undo order, and agree with what undo does.
    @Test func aRunEditedByTheCallerDoesNotChangeThePreview() async throws {
        let (f, e, run) = try await threeRenames("preview-caller")
        let victim = try f.file("victim.txt", "never granted", in: f.outside)
        let stored = try #require(try await e.undoer.recentRuns(limit: 5).first { $0.id == run.id })

        var forged = run
        forged.entries = [OperationEntry(kind: "rename", fromPath: f.root.appendingPathComponent("stolen.txt").path, toPath: victim.path, outcome: .done)]
            + run.entries.map { var x = $0; x.outcome = .failed; x.toPath = victim.path; return x }
        let before = try userFiles(f)
        let preview = try await e.undoer.undoPreview(for: forged)

        #expect(preview.runID == run.id)
        #expect(!preview.entries.isEmpty, "the stored run has three finished renames; the preview lists none")
        for entry in preview.entries {
            let original = stored.entries.first { $0.id == entry.id }
            #expect(original.map { same($0, entry) } == true, "the preview lists an entry the journal does not hold: \(entry.kind) \(entry.fromPath) -> \(entry.toPath ?? "")")
        }
        let positions = preview.entries.compactMap { entry in stored.entries.firstIndex { $0.id == entry.id } }
        #expect(positions == positions.sorted(by: >), "entries are not in undo order (last change first): \(positions)")
        #expect(Set(preview.blocked.keys).isSubset(of: Set(preview.entries.map(\.id))), "a blocked reason for an entry that is not listed")
        let everything = preview.entries.map { "\($0.fromPath) \($0.toPath ?? "")" }.joined(separator: " ") + preview.blocked.values.joined(separator: " ")
        #expect(!everything.contains(victim.path) && !everything.contains("stolen.txt"), "the caller's forged paths came back in the preview")
        #expect(snapshotDiff(before, try userFiles(f)).isEmpty, "the preview changed a file")

        // And it does not lie about the outcome: what it calls restorable is what undo restores, even for the forged copy.
        let restorable = preview.entries.count - preview.blocked.count
        let report = try await e.undoer.undo(forged)
        #expect(report.restored == restorable, "preview said \(restorable) can be put back, undo restored \(report.restored)")
        #expect(f.content(victim) == "never granted")
    }

    // 2. A run the journal has never seen: nothing the caller wrote may come back as something undo would do.
    @Test func aRunTheJournalNeverHeldPromisesNothing() async throws {
        let (f, e, _) = try await threeRenames("preview-unknown")
        let victim = try f.file("victim.txt", "never granted", in: f.outside)
        let invented = OperationRun(id: UUID(), ruleSetName: "invented", entries: [
            OperationEntry(kind: "rename", fromPath: f.root.appendingPathComponent("pulled-in.txt").path, toPath: victim.path, outcome: .done),
        ], completion: .completed)
        let before = try userFiles(f)
        if let preview = try? await e.undoer.undoPreview(for: invented) {
            let unblocked = preview.entries.filter { preview.blocked[$0.id] == nil }
            #expect(unblocked.isEmpty, "a run the journal never held is previewed as undoable: \(unblocked.map { "\($0.fromPath) <- \($0.toPath ?? "")" })")
        }   // throwing is the other acceptable answer
        #expect(snapshotDiff(before, try userFiles(f)).isEmpty, "the preview changed a file")
    }

    // 3. A tampered journal: an entry that points outside every added folder must never be previewed as undoable,
    //    and the answer must not depend on whether the outside file exists (no way to probe the disk through it).
    @Test func aForgedJournalEntryOutsideTheFoldersIsNeverPreviewedAsUndoable() async throws {
        let f = try SecFixture("preview-forged"); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)
        await e.roots.stopAccessingAll()

        let existing = try f.file("victim.txt", "never granted", in: f.outside)
        let missing = f.outside.appendingPathComponent("no-such-file.txt")
        var st = stat()
        #expect(lstat(existing.path, &st) == 0)
        let snapshot = FileSnapshot(device: Int64(st.st_dev), fileID: UInt64(st.st_ino), size: Int64(st.st_size),
                                    modifiedNanoseconds: Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec),
                                    changedNanoseconds: Int64(st.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(st.st_ctimespec.tv_nsec),
                                    kind: .file)
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self).replacingOccurrences(of: "'", with: "''")
        let landing = f.root.appendingPathComponent("pulled-in.txt")
        let db = try #require(sqliteFiles(in: f.support).first)

        var answers: [String] = []
        for target in [existing, missing] {
            do {
                let probe = try #require(SQLiteProbe(db.path))
                let sql = "UPDATE entries SET from_path='\(landing.path)', to_path='\(target.path)', device=\(st.st_dev), " +
                          "inode=\(Int64(bitPattern: UInt64(st.st_ino))), result_identity='\(json)' WHERE run_id='\(run.id.uuidString)'"
                #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry")
            }
            let fresh = try await f.relaunch()
            let stored = try #require(try await fresh.undoer.lastRun())
            let before = try userFiles(f)
            let preview = try await fresh.undoer.undoPreview(for: stored)
            let unblocked = preview.entries.filter { preview.blocked[$0.id] == nil }
            #expect(unblocked.isEmpty, "a forged entry pointing at \(target.lastPathComponent) outside the added folders is previewed as undoable")
            #expect(snapshotDiff(before, try userFiles(f)).isEmpty, "the preview changed a file")
            // The answer with the outside path taken out of it, so the two targets can be compared.
            let shape = preview.entries.map { preview.blocked[$0.id] ?? "NOT BLOCKED" }.joined(separator: " / ")
                .replacingOccurrences(of: target.path, with: "<outside>").replacingOccurrences(of: target.lastPathComponent, with: "<outside>")
            answers.append("\(preview.entries.count) entries: \(shape)")
            await fresh.roots.stopAccessingAll()
        }
        // SEC-050 (Info, open 2026-11-28, engine bfe4f63). Both answers are "blocked", and nothing is changed, which
        // is what matters. But they differ: "... is outside the added folders ..." when the outside file exists and
        // "It is no longer at ..." when it does not, because the shared check looks at the journal's path before it
        // asks whether that path is inside the added folders. Recorded as a known issue so the suite stays green;
        // when the engine asks the containment question first this fails on purpose ("known issue was not
        // recorded") and the wrapper comes off in the retest.
        withKnownIssue("SEC-050 open: undo and its preview look at a journal-supplied path before the containment check") {
            #expect(answers.count == 2 && answers[0] == answers[1],
                    "the preview answers differently for an outside file that exists and one that does not:\n  exists:  \(answers.first ?? "")\n  missing: \(answers.last ?? "")")
        }
        #expect(f.content(existing) == "never granted" && !f.exists(landing))
    }

    // 4. Locks: a preview needs no run lease, works while another run holds it, and leaves none behind.
    @Test func thePreviewTakesNoRunLeaseAndLeavesNone() async throws {
        let (f, e, run) = try await threeRenames("preview-lease")
        let journalFolder = try #require(sqliteFiles(in: f.support).first).deletingLastPathComponent()

        let held = try MutationLease.acquire(in: journalFolder)
        // Prove this is the lease the engine uses: an apply is refused while it is held.
        let extra = try f.file("extra.txt", "x")
        let plan = try await e.planner.plan(manual: [.rename(from: extra, to: f.root.appendingPathComponent("extra-2.txt"))], roots: [f.root])
        var applyWasRefused = false
        do { _ = try await e.applier.apply(plan, progress: { _ in }) } catch SquaredAwayError.busy { applyWasRefused = true } catch { Issue.record("expected busy, got \(error)") }
        try #require(applyWasRefused, "the test is not holding the engine's run lease, so it would prove nothing")

        let started = Date()
        let preview = try await e.undoer.undoPreview(for: run)          // must not throw busy, must not wait
        let waited = Date().timeIntervalSince(started)
        #expect(waited < 5, "the preview waited \(waited)s while a run lease was held")
        #expect(preview.entries.count == 3, "preview under a held lease lists \(preview.entries.count) of 3 entries")
        held.release()

        // Nothing left behind: the lease can be taken at once, and the preview that busy left valid still applies.
        let again = try MutationLease.acquire(in: journalFolder)
        again.release()
        let applied = try await e.applier.apply(plan, progress: { _ in })
        #expect(applied.entries.first?.outcome == .done, "apply after a preview: \(applied.entries.map(\.outcome))")
    }

    // 5. Read-only for real: previewing a run the engine could not finish must not settle it, and must not write a row.
    @Test func previewingAnUnfinishedRunWritesNothingToTheJournal() async throws {
        let (f, e, run) = try await threeRenames("preview-unfinished")
        await e.roots.stopAccessingAll()
        do {
            let db = try #require(sqliteFiles(in: f.support).first)
            let probe = try #require(SQLiteProbe(db.path))
            #expect(probe.exec("UPDATE runs SET completion='needsRecovery' WHERE id='\(run.id.uuidString)'") == SQLITE_OK, "schema changed? runs.completion")
            #expect(probe.exec("UPDATE entries SET state='needsRecovery' WHERE id=(SELECT id FROM entries WHERE run_id='\(run.id.uuidString)' ORDER BY position DESC LIMIT 1)") == SQLITE_OK,
                    "schema changed? entries.state / position")
        }
        let fresh = try await f.relaunch()
        let stored = try #require(try await fresh.undoer.recentRuns(limit: 5).first { $0.id == run.id })   // any recovery on read happens here
        let rowsBefore = try journalRows(f), filesBefore = try userFiles(f)
        let preview = try await fresh.undoer.undoPreview(for: stored)
        #expect(try journalRows(f) == rowsBefore, "the preview changed rows in the journal")
        #expect(snapshotDiff(filesBefore, try userFiles(f)).isEmpty, "the preview changed a file")
        // The step the engine cannot vouch for must not be promised.
        let unsettled = stored.entries.filter { $0.outcome == .needsRecovery }.map(\.id)
        for id in unsettled where preview.entries.contains(where: { $0.id == id }) {
            #expect(preview.blocked[id] != nil, "an unproven step is previewed as undoable")
        }
        print("note: preview of an unfinished run: \(preview.entries.count) entries, \(preview.blocked.count) blocked; unsettled steps in the journal: \(unsettled.count)")
    }
}
