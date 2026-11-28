import Darwin
import Foundation
import SQLite3
import Testing
@testable import SquaredAwayCore

// SEC-045: the journal must not grow forever, and pruning must never take away something undo still needs.
// Policy (chief, 2026-11-28): keep 90 days AND at least the newest 200 runs; never prune an unfinished or
// uncertain run. Pruning happens once per process, so a child process does the pruning and the parent inspects.
// The test backdates runs by editing the fixture's own journal directly; it knows the schema (version 1) and says
// so loudly if the schema moves.

@Suite("Child entry points (retention)", .enabled(if: Env.isChild))
struct RetentionChildEntryPoints {
    @Test(.enabled(if: Env.child("childApplyOneMove")))
    func childApplyOneMove() async throws {
        let f = SecFixture(existingBase: Env.childArg)
        let e = try await f.relaunch()
        let run = try await f.applyOps(e, [f.move(f.root.appendingPathComponent("trigger.txt"), f.root.appendingPathComponent("trigger-moved.txt"))])
        print("child run \(run.id) \(run.entries.map(\.outcome))")
    }
}

@Suite("SEC-045: journal retention", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct RetentionTests {

    @Test(.timeLimit(.minutes(10)))
    func oldRunsArePrunedButNeverTheNewest200OrAnUncertainOne() async throws {
        let total = 206
        let f = try SecFixture("retention"); let e = try await f.live()
        var ids: [UUID] = []
        for i in 0..<total {
            let src = try f.file("r\(i).txt", "r\(i)")
            let run = try await f.applyOps(e, [f.move(src, f.root.appendingPathComponent("r\(i)-moved.txt"))])
            ids.append(run.id)
        }
        try f.file("trigger.txt", "t")
        await e.roots.stopAccessingAll()

        let db = try #require(sqliteFiles(in: f.support).first)
        do {
            let probe = try #require(SQLiteProbe(db.path))
            #expect(probe.scalar("SELECT COUNT(*) FROM runs") == String(total), "schema changed? cannot count runs")
            // Everything becomes 100 days old; the oldest run is marked uncertain; the second oldest keeps a pending entry.
            #expect(probe.exec("UPDATE runs SET date = date - 8640000") == SQLITE_OK, "schema changed? runs.date")
            #expect(probe.exec("UPDATE runs SET completion='needsRecovery' WHERE id='\(ids[0].uuidString)'") == SQLITE_OK)
            #expect(probe.exec("UPDATE entries SET state='needsRecovery' WHERE run_id='\(ids[1].uuidString)'") == SQLITE_OK)
        }

        let outcome = try Child.run("childApplyOneMove", arg: f.base.path, timeout: 120)
        #expect(outcome.cleanExit, "the child that triggers pruning failed: \(outcome)")

        let probe = try #require(SQLiteProbe(db.path, readOnly: true))
        func exists(_ id: UUID) -> Bool { probe.scalar("SELECT COUNT(*) FROM runs WHERE id='\(id.uuidString)'") == "1" }
        let remaining = Int(probe.scalar("SELECT COUNT(*) FROM runs") ?? "") ?? -1
        // Pruning runs at the START of the child's apply, before the child's own run is written. At that moment there
        // are 206 runs: the newest 200 stay, the 6 oldest are candidates, two of those are protected (uncertain,
        // unsettled entry), so 4 are pruned. Then the child's run is added: 206 - 4 + 1 = 203.
        #expect(remaining == total - 4 + 1, "runs after pruning: \(remaining) (expected \(total - 4 + 1))")
        #expect(exists(ids[0]), "a run marked needsRecovery was pruned")
        #expect(exists(ids[1]), "a run with an unsettled entry was pruned")
        for i in 2...5 { #expect(!exists(ids[i]), "old run \(i) was not pruned") }
        for i in 6..<total { if !exists(ids[i]) { Issue.record("run \(i), one of the newest 200, was pruned"); break } }
        #expect(probe.scalar("SELECT COUNT(*) FROM entries WHERE run_id NOT IN (SELECT id FROM runs)") == "0", "orphaned entries left behind")
        #expect(probe.scalar("PRAGMA integrity_check") == "ok")
        let wal = URL(fileURLWithPath: db.path + "-wal")
        let walBytes = (try? FileManager.default.attributesOfItem(atPath: wal.path)[.size] as? NSNumber)?.intValue ?? 0
        #expect(walBytes <= 8 << 20, "the WAL file is \(walBytes) bytes after pruning")

        // The files those pruned runs moved are untouched: pruning forgets history, it never touches user files.
        for i in 2...5 { #expect(f.content(f.root.appendingPathComponent("r\(i)-moved.txt")) == "r\(i)") }
        // And a kept run is still undoable.
        let fresh = try await f.relaunch()
        let recent = try await fresh.undoer.recentRuns(limit: 500)
        let kept = try #require(recent.first { $0.id == ids[total - 1] }, "the newest test run is missing from the log")
        let report = try await fresh.undoer.undo(kept)
        #expect(report.restored == 1)
        #expect(f.content(f.root.appendingPathComponent("r\(total - 1).txt")) == "r\(total - 1)")
    }
}
