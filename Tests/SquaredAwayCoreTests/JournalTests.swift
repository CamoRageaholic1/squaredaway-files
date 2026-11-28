import Foundation
import SQLite3
import Testing
@testable import SquaredAwayCore

@Suite(.serialized) struct JournalTests {
    private func journal(_ r: Rig) -> String { Paths.join(Paths.canonicalFolder(r.support.p("Journal")), "operations.sqlite") }

    @Test func pragmasAreDurableAndDefensive() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        _ = try await r.undoer.recentRuns(limit: 1)
        let db = try SQLiteDatabase(path: journal(r))
        #expect(try db.rows("PRAGMA journal_mode").first?.first?.text == "wal")
        #expect(try db.rows("PRAGMA user_version").first?.first?.int == 3)
    }

    @Test func damagedJournalIsSetAsideAndNothingChanges() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "A")
        // A journal file that is not a database, found before anything opened it.
        try FileManager.default.createDirectory(atPath: r.support.p("Journal"), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let path = journal(r)
        try Data(repeating: 0x5A, count: 4096).write(to: URL(fileURLWithPath: path))
        chmod(path, 0o600)
        let plan = try await r.manual([.rename(from: d.at("a"), to: d.at("b"))])
        await #expect(throws: SquaredAwayError.self) { _ = try await r.applier.apply(plan, progress: { _ in }) }
        #expect(d.read("a") == "A" && !d.exists("b"))
        let aside = try FileManager.default.contentsOfDirectory(atPath: Paths.parent(path)).filter { $0.hasPrefix("journal.corrupt-") }
        #expect(aside.contains { $0.hasSuffix(".sqlite") })
    }

    @Test func newerSchemaRefusesChanges() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "A")
        _ = try await r.undoer.recentRuns(limit: 1)
        try SQLiteDatabase(path: journal(r)).execute("PRAGMA user_version=99")
        let later = try Rig(d, support: r.support)
        let plan = try await later.manual([.rename(from: d.at("a"), to: d.at("b"))])
        await #expect(throws: SquaredAwayError.self) { _ = try await later.applier.apply(plan, progress: { _ in }) }
        #expect(d.read("a") == "A")
    }

    @Test func sharedWritableSupportFolderIsRefused() async throws {
        let d = try TempDir(); defer { d.remove() }
        let support = try TempDir("support"); defer { support.remove() }
        chmod(support.path, 0o777)
        let r = try Rig(d, support: support)
        try d.file("a", "A")
        let plan = try await r.manual([.rename(from: d.at("a"), to: d.at("b"))])
        await #expect(throws: SquaredAwayError.self) { _ = try await r.applier.apply(plan, progress: { _ in }) }
        #expect(d.read("a") == "A")
    }

    @Test func interruptedUndoResumes() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "A"); try d.file("b", "B")
        let run = try await r.run([.rename(from: d.at("a"), to: d.at("a2")), .rename(from: d.at("b"), to: d.at("b2"))])
        let stored = try #require(try await r.log.run(id: run.id))
        // An undo that died after reversing "b2" on disk but before recording it, and before touching "a2".
        for entry in stored.entries { try await r.log.markUndoing(entry.id) }
        try FileManager.default.moveItem(atPath: d.p("b2"), toPath: d.p("b"))
        let resumed = try await Rig(d, support: r.support).undoer.undo(run)
        #expect(resumed.restored == 1 && resumed.skipped.isEmpty)
        #expect(d.read("a") == "A" && d.read("b") == "B")
        let final = try #require(try await r.undoer.lastRun())
        #expect(final.entries.allSatisfy { $0.outcome == .undone })
    }

    @Test func retentionKeepsRecentNewestAndUncertainRuns() async throws {
        let d = try TempDir(); defer { d.remove() }
        let support = try TempDir("support"); defer { support.remove() }
        let log = OperationLog(supportDirectory: support.url)
        let old = Date().addingTimeInterval(-200 * 86_400)
        func add(_ date: Date, _ completion: RunCompletion = .completed) async throws -> UUID {
            let id = UUID()
            try await log.beginRun(id: id, date: date, ruleSetName: "r", entries: [
                OperationLog.Entry(id: UUID(), position: 0, kind: "rename", fromPath: d.p("x"), toPath: d.p("y"), state: .skipped, crossVolume: false)])
            try await log.finishRun(id, completion: completion)
            return id
        }
        let uncertain = try await add(old.addingTimeInterval(-1), .needsRecovery)
        var oldIDs: [UUID] = []
        for i in 0..<250 { oldIDs.append(try await add(old.addingTimeInterval(Double(i)))) }
        var recent: [UUID] = []
        for _ in 0..<5 { recent.append(try await add(Date())) }

        let fresh = OperationLog(supportDirectory: support.url)   // a new process start prunes once
        let kept = Set(try await fresh.recentRuns(limit: 10_000).map(\.id))
        #expect(kept.contains(uncertain))
        #expect(recent.allSatisfy(kept.contains))
        #expect(kept.count == 201)   // the newest 200 (the 5 recent among them) plus the uncertain one
        #expect(!kept.contains(oldIDs[0]) && kept.contains(oldIDs[249]))
        let wal = Paths.join(Paths.canonicalFolder(support.p("Journal")), "operations.sqlite-wal")
        let walSize = (try? FileManager.default.attributesOfItem(atPath: wal)[.size] as? Int) ?? 0
        #expect(walSize <= OperationLog.walSizeLimitBytes)
    }
}
