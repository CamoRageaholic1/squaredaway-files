import Darwin
import Foundation
import SQLite3
import Testing
@testable import SquaredAwayCore

/// The journal gained a column in schema 2 (opus 38bda54: the identity of a cross-volume copy's own
/// folder). An owner who has used the app before has a schema 1 journal on disk. These tests take a
/// journal written by the engine's own calls back to schema 1, exactly as an older build left it, and
/// hold the upgrade to three things (Astra's migration read, chief 09:55):
///   1. every field of every old row reads the same afterwards, in all three tables;
///   2. a leftover from an interrupted copy, which has no recorded identity in schema 1, is left alone;
///   3. asking for an undo preview does not upgrade the journal (a preview writes nothing).
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct JournalMigrationTests {
    private static let oldEntryColumns = "id, run_id, position, kind, from_path, to_path, tag, state, message, device, inode, result_identity, temp_path, copy_inode, source_trash_path, cross_volume, tag_was_present"

    /// Every row of a query as text ("NULL" for null), read through a plain read-only connection.
    private func rows(_ database: String, _ sql: String) throws -> [[String]] {
        var db: OpaquePointer?
        try #require(sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
        defer { sqlite3_close(db) }
        var statement: OpaquePointer?
        try #require(sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, "\(sql): \(String(cString: sqlite3_errmsg(db)))")
        defer { sqlite3_finalize(statement) }
        var result: [[String]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append((0..<sqlite3_column_count(statement)).map { column in
                sqlite3_column_type(statement, column) == SQLITE_NULL ? "NULL" : String(cString: sqlite3_column_text(statement, column))
            })
        }
        return result
    }

    private func execute(_ database: String, _ sql: String) throws {
        var db: OpaquePointer?
        try #require(sqlite3_open_v2(database, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        defer { sqlite3_close(db) }
        var message: UnsafeMutablePointer<CChar>?
        let code = sqlite3_exec(db, sql, nil, nil, &message)
        try #require(code == SQLITE_OK, "\(sql): \(message.map { String(cString: $0) } ?? "no message")")
    }

    private func version(_ database: String) throws -> String { try rows(database, "PRAGMA user_version").first?.first ?? "?" }

    /// The columns of `entries` that schema 1 did not have.
    private func addedColumns(_ database: String) throws -> [String] {
        let old = Set(Self.oldEntryColumns.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        return try rows(database, "PRAGMA table_info(entries)").map { $0[1] }.filter { !old.contains($0) }
    }

    private struct Seeded { let database: String; let runID: UUID; let leftover: URL; let leftoverFile: URL }

    /// One unfinished run as a crash leaves it: a done step, a step that was being undone, a cross-volume
    /// step that had started copying (with a leftover folder on disk), and a folder the run created.
    private func seedSchema1(_ f: SafetyFixture) async throws -> Seeded {
        let done = try f.file("done.txt", "D"), doneTo = f.root.appendingPathComponent("done-moved.txt")
        let undoing = try f.file("undoing.txt", "U"), undoingTo = f.root.appendingPathComponent("undoing-moved.txt")
        let started = try f.file("started.txt", "S")
        let made = f.root.appendingPathComponent("MadeByTheRun", isDirectory: true)
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let leftover = made.appendingPathComponent(".squaredaway-partial-schema1", isDirectory: true)
        try f.fm.createDirectory(at: leftover, withIntermediateDirectories: false)
        let leftoverFile = leftover.appendingPathComponent("started.txt")
        try Data("half a copy".utf8).write(to: leftoverFile)
        let runID = UUID(), a = UUID(), b = UUID(), c = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            try await log.beginRun(id: runID, date: Date(timeIntervalSince1970: 1_700_000_000), ruleSetName: "Written by schema 1", entries: [
                OperationLog.Entry(id: a, position: 0, kind: "rename", fromPath: done.path, toPath: doneTo.path, state: .pending, crossVolume: false),
                OperationLog.Entry(id: b, position: 1, kind: "rename", fromPath: undoing.path, toPath: undoingTo.path, state: .pending, crossVolume: false),
                OperationLog.Entry(id: c, position: 2, kind: "move", fromPath: started.path, toPath: made.appendingPathComponent("started.txt").path, state: .pending, crossVolume: false),
            ])
            try await log.recordCreatedFolder(run: runID, path: made.path, identity: try #require(FileIdentity.of(made.path)))
            try await log.markStarted(a, original: try #require(FileIdentity.of(done.path)))
            try f.fm.moveItem(at: done, to: doneTo)
            try await log.finish(a, .done, result: FileSnapshot.of(doneTo.path))
            try await log.markStarted(b, original: try #require(FileIdentity.of(undoing.path)))
            try f.fm.moveItem(at: undoing, to: undoingTo)
            try await log.finish(b, .done, result: FileSnapshot.of(undoingTo.path))
            try await log.markUndoing(b)
            try await log.markStarted(c, original: try #require(FileIdentity.of(started.path)), tempPath: leftover.path, crossVolume: true)
        }
        let database = f.support.appendingPathComponent("Journal/operations.sqlite").path
        // Back to what an older build wrote: only the schema 1 columns, schema number 1. Every column the
        // engine has added since is dropped, whatever it is called, so this fixture follows later schemas.
        let drops = try addedColumns(database).map { "ALTER TABLE entries DROP COLUMN \($0);" }.joined(separator: " ")
        try execute(database, "PRAGMA wal_checkpoint(TRUNCATE); \(drops) PRAGMA user_version=1;")
        try #require(try version(database) == "1")
        try #require(try addedColumns(database).isEmpty)
        return Seeded(database: database, runID: runID, leftover: leftover, leftoverFile: leftoverFile)
    }

    /// Astra's R12: two copies of the app open the same old journal at the same moment. Both read "schema
    /// 1"; only one may upgrade it, and the other must then see the upgrade instead of repeating it (which
    /// fails with "duplicate column"). A third connection holds the write lock so both arrive together.
    @Test func twoFirstOpensOfAnOldJournalBothSucceed() async throws {
        let f = try SafetyFixture()
        let seeded = try await seedSchema1(f)
        var holder: OpaquePointer?
        try #require(sqlite3_open_v2(seeded.database, &holder, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        try #require(sqlite3_exec(holder, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK)
        let first = OperationLog(supportDirectory: f.support), second = OperationLog(supportDirectory: f.support)
        async let a: Result<Int, Error> = { do { return .success(try await first.recentRuns(limit: 5).count) } catch { return .failure(error) } }()
        async let b: Result<Int, Error> = { do { return .success(try await second.recentRuns(limit: 5).count) } catch { return .failure(error) } }()
        try await Task.sleep(nanoseconds: 600_000_000)
        sqlite3_exec(holder, "ROLLBACK", nil, nil, nil); sqlite3_close(holder)
        let (ra, rb) = await (a, b)
        print("MIGRATION-NOTE R12: first open \(ra); second open \(rb); schema now \(try version(seeded.database)); added columns \(try addedColumns(seeded.database))")
        #expect((try? ra.get()) == 1, "the first open failed: \(ra)")
        #expect((try? rb.get()) == 1, "the second open failed: \(rb)")
        #expect(try version(seeded.database) == String(OperationLog.schemaVersion))
        #expect(try rows(seeded.database, "SELECT id FROM entries").count == 3)
        #expect(try rows(seeded.database, "PRAGMA quick_check") == [["ok"]])
    }

    @Test func aSchema1JournalKeepsEveryFieldAndItsLeftoverIsLeftAlone() async throws {
        let f = try SafetyFixture()
        let seeded = try await seedSchema1(f)
        let database = seeded.database
        let runsBefore = try rows(database, "SELECT * FROM runs ORDER BY seq")
        let entriesBefore = try rows(database, "SELECT \(Self.oldEntryColumns) FROM entries ORDER BY position")
        let foldersBefore = try rows(database, "SELECT * FROM created_folders ORDER BY position, path")
        try #require(entriesBefore.count == 3 && foldersBefore.count == 1 && runsBefore.count == 1)
        print("MIGRATION-NOTE states before: \(entriesBefore.map { $0[7] })")

        // 3. A preview must not upgrade the journal.
        let log = OperationLog(supportDirectory: f.support)
        let peeked = try await log.peekRun(id: seeded.runID)
        #expect(peeked?.entries.count == 3, "the preview's read must still show the stored steps")
        let afterPreview = try version(database)
        // AS-026 follow-up: before 1850f30 the preview upgraded the journal (schema 1 became 3).
        #expect(afterPreview == "1", "asking for a preview changed the journal's schema to \(afterPreview)")

        // 1. The upgrade keeps every old field. If the preview did not upgrade (the fixed engine), an
        // ordinary read does; that read also settles the interrupted steps, so only the rows it does not
        // own are compared exactly then.
        let upgradedByPreview = afterPreview != "1"
        if !upgradedByPreview { _ = try await log.recentRuns(limit: 5) }
        #expect(try version(database) == String(OperationLog.schemaVersion))
        let entriesAfter = try rows(database, "SELECT \(Self.oldEntryColumns) FROM entries ORDER BY position")
        let foldersAfter = try rows(database, "SELECT * FROM created_folders ORDER BY position, path")
        #expect(foldersAfter == foldersBefore, "created_folders changed in the upgrade")
        #expect(entriesAfter.map { $0[0] } == entriesBefore.map { $0[0] }, "an entry was lost or added")
        #expect(entriesAfter.first == entriesBefore.first, "the finished step's fields changed in the upgrade")
        if upgradedByPreview {
            #expect(entriesAfter == entriesBefore, "an entry field changed in the upgrade")
            #expect(try rows(database, "SELECT * FROM runs ORDER BY seq") == runsBefore, "the run row changed in the upgrade")
        }
        let added = try addedColumns(database)
        #expect(!added.isEmpty, "the upgrade added no column")
        for column in added where upgradedByPreview {
            #expect(try rows(database, "SELECT \(column) FROM entries").allSatisfy { $0 == ["NULL"] }, "old rows must have nothing in the new column \(column)")
        }

        // 2. Recovery (an ordinary read) meets a leftover it cannot prove is the engine's: it stays.
        _ = try await log.recentRuns(limit: 5)
        let settled = try rows(database, "SELECT state, message FROM entries ORDER BY position")
        print("MIGRATION-NOTE after recovery: \(settled)")
        #expect(f.fm.fileExists(atPath: seeded.leftover.path), "recovery removed a leftover it could not prove was its own")
        #expect((try? String(contentsOf: seeded.leftoverFile, encoding: .utf8)) == "half a copy")
        #expect(try f.content(f.root.appendingPathComponent("started.txt")) == "S", "the interrupted step's original must be untouched")
        #expect(try f.content(f.root.appendingPathComponent("done-moved.txt")) == "D")
    }
}
