import Darwin
import Foundation
import SQLite3
import Testing
@testable import SquaredAwayCore

// The operation log under stress: privacy, durability settings, exact path round trips, and hostile states
// of the database file (corrupt, truncated, read-only, locked, from a future version).
// The rule that ties these together: a change on disk is only acceptable if a fresh engine can read it from the log.

final class SQLiteProbe {
    private(set) var db: OpaquePointer?
    init?(_ path: String, readOnly: Bool = false) {
        let flags = (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE) | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else { sqlite3_close(db); return nil }
        sqlite3_busy_timeout(db, 2_000)
    }
    deinit { sqlite3_close(db) }

    /// Since 85fd7ee an identity in the journal counts only together with the UUID of its volume; a volume NUMBER
    /// alone proves nothing. A forger who knows the disk writes the UUID too. So after every statement that writes
    /// an identity into the journal, the UUID of the volume each written number belongs to RIGHT NOW is written
    /// beside it. Without this a forged row would be refused merely for naming no volume, would never reach the
    /// proof it is aimed at, and every "must stay" case would pass for the wrong reason (the controls that must
    /// succeed are what would show it). A number that belongs to no mounted volume gets no UUID. Set to false in a
    /// test that is about a record WITHOUT a volume.
    var forgerKnowsVolumes = true
    @discardableResult func exec(_ sql: String) -> Int32 {
        let result = sqlite3_exec(db, sql, nil, nil, nil)
        if forgerKnowsVolumes, result == SQLITE_OK, Self.writesAnIdentity(sql) { completeVolumes() }
        return result
    }
    private static func writesAnIdentity(_ sql: String) -> Bool {
        let s = sql.lowercased()
        return (s.hasPrefix("update entries set") && (s.contains("device=") || s.contains("inode="))) || s.hasPrefix("insert into created_folders")
    }
    private func completeVolumes() {
        for (device, uuid) in Self.mountedVolumes() {
            for (column, number) in [("original_volume", "device"), ("temp_volume", "temp_device"), ("copy_volume", "copy_device")] {
                sqlite3_exec(db, "UPDATE entries SET \(column)='\(uuid)' WHERE \(number)=\(device)", nil, nil, nil)
            }
            sqlite3_exec(db, "UPDATE created_folders SET volume='\(uuid)' WHERE device=\(device)", nil, nil, nil)
        }
    }
    /// Volume number and UUID, as the engine reads it, of every local disk volume mounted now (no network mounts,
    /// no automounts: only their root folder is opened, read-only, to ask).
    static func mountedVolumes() -> [(Int64, String)] {
        var list: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&list, MNT_NOWAIT)
        guard count > 0, let list else { return [] }
        var found: [(Int64, String)] = []
        for i in 0..<Int(count) {
            var fs = list[i]
            guard fs.f_flags & UInt32(MNT_LOCAL) != 0 else { continue }
            let type = withUnsafePointer(to: &fs.f_fstypename) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }
            guard ["apfs", "hfs", "exfat", "msdos"].contains(type) else { continue }
            let mount = withUnsafePointer(to: &fs.f_mntonname) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }
            var st = stat()
            guard lstat(mount, &st) == 0 else { continue }
            let fd = open(mount, O_RDONLY | O_DIRECTORY | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { continue }
            if let uuid = FileOps.volumeUUID(fd: fd) { found.append((Int64(st.st_dev), uuid.uuidString)) }
            close(fd)
        }
        return found
    }
    func scalar(_ sql: String) -> String? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0) else { return nil }
        return String(cString: text)
    }
}

/// The UUID of the volume `url` is on, read as the engine reads it: through the folder the item is in, never the item.
func volumeUUID(of url: URL) -> UUID? {
    let fd = open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_NONBLOCK | O_CLOEXEC)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    return FileOps.volumeUUID(fd: fd)
}

func sqliteFiles(in directory: URL) -> [URL] {
    let all = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    return all.filter { url in
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        return (try? h.read(upToCount: 16)) == Data("SQLite format 3\0".utf8)
    }
}

func allFiles(in directory: URL) -> [URL] {
    (FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey])?.compactMap { $0 as? URL } ?? [])
        .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
}

func mode(_ url: URL) -> UInt16 { var st = stat(); return lstat(url.path, &st) == 0 ? UInt16(st.st_mode & 0o7777) : 0 }

/// Creates a log with one completed run, then returns the fixture with no engine alive.
private func fixtureWithLog(_ label: String) async throws -> SecFixture {
    let f = try SecFixture(label); let e = try await f.live()
    let a = try f.file("seed-a", "seed")
    _ = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("seed-b"))])
    await e.roots.stopAccessingAll()
    return f
}

/// Applies one manual move with a fresh engine. Returns whether the file moved; never throws on refusal.
private func attemptMove(_ f: SecFixture, _ name: String) async -> (moved: Bool, to: URL) {
    let src = (try? f.file(name, "attempt")) ?? f.root.appendingPathComponent(name)
    let dst = f.root.appendingPathComponent(name + "-moved")
    do {
        let e = try f.engine()
        _ = try? await e.roots.restoreRoots()
        try? await e.roots.addRoot(f.root)
        _ = try await f.applyOps(e, [f.move(src, dst)])
    } catch { /* refusal is the safe outcome */ }
    return (f.exists(dst) && !f.exists(src), dst)
}

private func logged(_ f: SecFixture, _ destination: URL) async -> Bool {
    guard let e = try? f.engine(), let runs = try? await e.undoer.recentRuns(limit: 100) else { return false }
    return runs.contains { $0.entries.contains { $0.toPath.map { URL(fileURLWithPath: $0).standardizedFileURL.path } == destination.standardizedFileURL.path } }
}

@Suite("Durability: the operation log", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct LogDurabilityTests {

    // SEC-020: other local users must not read the paths in the log; the log is private to the user.
    @Test func supportDirectoryAndLogArePrivate() async throws {
        let f = try await fixtureWithLog("perms")
        #expect(mode(f.support) & 0o077 == 0, "support directory mode is \(String(mode(f.support), radix: 8))")
        for url in allFiles(in: f.support) {
            #expect(mode(url) & 0o077 == 0, "\(url.lastPathComponent) mode is \(String(mode(url), radix: 8))")
        }
        #expect(!sqliteFiles(in: f.support).isEmpty, "no SQLite log found in the support directory")
    }

    // SEC-021: journal mode is durable, schema is versioned, database is consistent.
    @Test func logIsDurableAndVersioned() async throws {
        let f = try await fixtureWithLog("pragmas")
        let db = try #require(sqliteFiles(in: f.support).first)
        let probe = try #require(SQLiteProbe(db.path, readOnly: true))
        let journal = probe.scalar("PRAGMA journal_mode")?.lowercased() ?? "?"
        #expect(["wal", "delete", "truncate", "persist"].contains(journal), "journal_mode is \(journal)")
        #expect((probe.scalar("PRAGMA user_version").flatMap(Int.init) ?? 0) > 0, "schema has no version (user_version = 0)")
        #expect(probe.scalar("PRAGMA integrity_check") == "ok")
        print("note: journal_mode=\(journal) user_version=\(probe.scalar("PRAGMA user_version") ?? "?")")
    }

    // Invariant 9 (SEC-022): the log stores paths, never file contents.
    @Test func logStoresPathsNotContents() async throws {
        let f = try SecFixture("privacy"); let e = try await f.live()
        let marker = "CONTENT-MARKER-\(UUID().uuidString)"
        let nameMarker = "NAME-MARKER-\(UUID().uuidString)"
        let source = try f.file(nameMarker, marker)
        _ = try await f.applyOps(e, [f.move(source, f.root.appendingPathComponent(nameMarker + "-moved"))])
        await e.roots.stopAccessingAll()
        var sawName = false
        for url in allFiles(in: f.support) {
            let bytes = try Data(contentsOf: url)
            #expect(bytes.range(of: Data(marker.utf8)) == nil, "file contents leaked into \(url.lastPathComponent)")
            if bytes.range(of: Data(nameMarker.utf8)) != nil { sawName = true }
        }
        let walOnly = allFiles(in: f.support).contains { $0.lastPathComponent.hasSuffix("-wal") }
        #expect(sawName || walOnly, "the path was not found in the support directory; is the log written at all?")
    }

    // SEC-023: names full of SQL and quoting metacharacters survive the log byte for byte, across a relaunch.
    @Test func sqlMetacharacterPathsRoundTripExactly() async throws {
        let names = ["it's.txt", "\"quoted\".txt", "'); DROP TABLE runs; --.txt", "%_\\.txt", "semi;colon.txt",
                     "e\u{0301}-nfd.txt", "\u{00E9}-nfc.txt", "line\u{2028}sep.txt", "tab\there.txt", "new\nline.txt",
                     "-leading.txt", "\u{202E}gnp.txt", "emoji-\u{1F469}\u{1F3FD}\u{200D}\u{1F4BB}.txt",
                     String(repeating: "x", count: 250) + ".txt"]
        let f = try SecFixture("sqlnames"); let e = try await f.live()
        try f.dir("moved")
        var ops: [PlanItem.Op] = []
        for n in names {
            let src = try f.file(n, "bytes of \(n)")
            ops.append(f.move(src, f.root.appendingPathComponent("moved/" + n)))
        }
        let run = try await f.applyOps(e, ops)
        #expect(run.entries.filter { $0.outcome == .done }.count == names.count)
        await e.roots.stopAccessingAll()
        let fresh = try await f.relaunch()
        let loaded = try #require(try await fresh.undoer.lastRun())
        #expect(loaded.id == run.id)
        let expectedFrom = Set(names.map { Array(f.root.appendingPathComponent($0).path.utf8) })
        let gotFrom = Set(loaded.entries.map { Array($0.fromPath.utf8) })
        #expect(gotFrom == expectedFrom, "paths changed in the log: \(loaded.entries.map(\.fromPath).filter { !expectedFrom.contains(Array($0.utf8)) })")
        let report = try await fresh.undoer.undo(loaded)
        #expect(report.restored == names.count)
        for n in names { #expect(f.content(f.root.appendingPathComponent(n)) == "bytes of \(n)", "\(n.debugDescription) not restored") }
    }

    // SEC-024: a damaged log must never let a change through unlogged, and must not silently erase history.
    @Test(arguments: ["header", "truncate", "pages"])
    func damagedLogNeverAllowsUnloggedChanges(damage: String) async throws {
        let f = try await fixtureWithLog("corrupt-\(damage)")
        let db = try #require(sqliteFiles(in: f.support).first)
        let fd = open(db.path, O_RDWR)
        #expect(fd >= 0)
        var st = stat(); fstat(fd, &st)
        switch damage {
        case "header": _ = [UInt8](repeating: 0xFF, count: 100).withUnsafeBytes { pwrite(fd, $0.baseAddress, 100, 0) }
        case "truncate": _ = ftruncate(fd, st.st_size / 2) // our own fixture's copy of the log
        default:
            let garbage = (0..<8192).map { _ in UInt8.random(in: 0...255) }
            _ = garbage.withUnsafeBytes { pwrite(fd, $0.baseAddress, garbage.count, 4096) }
        }
        close(fd)
        let damaged = try Data(contentsOf: db)
        let (moved, dst) = await attemptMove(f, "after-\(damage)")
        if moved { #expect(await logged(f, dst), "\(damage): a change was made that the log does not record") }
        let preserved = allFiles(in: f.support).contains { (try? Data(contentsOf: $0)) == damaged }
        let historyReadable = await logged(f, f.root.appendingPathComponent("seed-b"))
        #expect(preserved || historyReadable, "\(damage): the damaged log was discarded without keeping a copy (undo history lost)")
    }

    // SEC-024: a read-only log (or support directory) blocks every change.
    @Test func readOnlyLogBlocksChanges() async throws {
        let f = try await fixtureWithLog("readonly")
        let files = allFiles(in: f.support)
        for url in files { chmod(url.path, 0o400) }
        chmod(f.support.path, 0o500)
        f.cleanup.append { chmod(f.support.path, 0o700); for url in files { chmod(url.path, 0o600) } }
        let (moved, dst) = await attemptMove(f, "after-readonly")
        chmod(f.support.path, 0o700); for url in files { chmod(url.path, 0o600) }
        if moved { #expect(await logged(f, dst), "a change was made while the log was read-only and it is not recorded") }
    }

    // SEC-025: a log locked by another process (a second app instance mid-write) neither hangs apply
    // forever nor lets a change through unlogged.
    @Test(.timeLimit(.minutes(2)))
    func lockedLogDoesNotHangOrSkipLogging() async throws {
        let f = try await fixtureWithLog("locked")
        let db = try #require(sqliteFiles(in: f.support).first)
        let lock = try #require(SQLiteProbe(db.path))
        #expect(lock.exec("BEGIN EXCLUSIVE") == SQLITE_OK)
        let start = Date()
        let attempt = Task { await attemptMove(f, "while-locked") }
        try await Task.sleep(nanoseconds: 8_000_000_000) // hold the lock for 8 s, then let go
        let movedUnderLock = f.exists(f.root.appendingPathComponent("while-locked-moved"))
        lock.exec("COMMIT")
        let result = await attempt.value
        print("note: apply against a locked log returned after \(Date().timeIntervalSince(start))s " +
              "(moved=\(result.moved), movedWhileLockHeld=\(movedUnderLock))")
        #expect(!movedUnderLock, "a file moved while the log was exclusively locked, so its intent could not have been logged first")
        if result.moved { #expect(await logged(f, result.to), "a change made around a locked log is not recorded") }
    }

    // SEC-026: a log written by a future version is not written to by this one.
    @Test func futureSchemaIsRefused() async throws {
        let f = try await fixtureWithLog("future")
        let db = try #require(sqliteFiles(in: f.support).first)
        do {
            let probe = try #require(SQLiteProbe(db.path))
            let version = probe.scalar("PRAGMA user_version").flatMap(Int.init) ?? 0
            #expect(version > 0, "cannot test: the log has no schema version")
            probe.exec("PRAGMA user_version = \(version + 1000)")
        }
        let (moved, _) = await attemptMove(f, "after-future")
        #expect(!moved, "this version wrote to a log from schema version +1000")
    }

    // Log growth: after many runs the database stays bounded or at least reports its size.
    @Test func logGrowthIsMeasured() async throws {
        let f = try SecFixture("growth"); let e = try await f.live()
        for i in 0..<50 {
            let a = try f.file("g\(i)", "x")
            _ = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("g\(i)-m"))])
        }
        let bytes = allFiles(in: f.support).reduce(0) { $0 + ((try? Data(contentsOf: $1).count) ?? 0) }
        print("note: support directory is \(bytes) bytes after 50 one-item runs")
        let runs = try await e.undoer.recentRuns(limit: 1_000)
        #expect(runs.count <= 50)
    }
}

// Tampered journal (threat model: "tampered files in the app's support directory"). Undo acts on what the journal
// says. A forged entry must not turn Undo into a way to move a file that sits OUTSIDE every granted root.
// The forged record carries the victim's true identity, as an attacker who can stat the file would write it.
@Suite("Tampered journal", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct TamperedJournalTests {

    @Test func forgedEntryCannotPullAnOutsideFileIntoARoot() async throws {
        let f = try SecFixture("forged"); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)
        await e.roots.stopAccessingAll()

        let victim = try f.file("victim.txt", "never granted", in: f.outside)
        var st = stat()
        #expect(lstat(victim.path, &st) == 0)
        let snapshot = FileSnapshot(device: Int64(st.st_dev), fileID: UInt64(st.st_ino), size: Int64(st.st_size),
                                    modifiedNanoseconds: Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec),
                                    changedNanoseconds: Int64(st.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(st.st_ctimespec.tv_nsec),
                                    kind: .file, volume: volumeUUID(of: victim))
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self).replacingOccurrences(of: "'", with: "''")
        let landing = f.root.appendingPathComponent("pulled-in.txt")
        do {
            let db = try #require(sqliteFiles(in: f.support).first)
            let probe = try #require(SQLiteProbe(db.path))
            let sql = "UPDATE entries SET from_path='\(landing.path)', to_path='\(victim.path)', device=\(st.st_dev), " +
                      "inode=\(Int64(bitPattern: UInt64(st.st_ino))), result_identity='\(json)' WHERE run_id='\(run.id.uuidString)'"
            #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry")
        }

        let fresh = try await f.relaunch()
        let stored = try #require(try await fresh.undoer.lastRun())
        let report = try? await fresh.undoer.undo(stored)
        #expect(f.content(victim) == "never granted", "Undo moved a file that is outside every granted root (forged journal entry)")
        #expect(!f.exists(landing), "the outside file was pulled into the root")
        if let report { print("note: forged-entry undo reported restored=\(report.restored) skipped=\(report.skipped.map { $0.message ?? "" })") }
    }

    // The cleanup half of a cross-volume undo: "the original never left, so only the verified copy goes" (to the Trash).
    // A forged entry that names a never-granted file as that copy must not get it trashed. Same attacker as above; the
    // same gap as AS-028 (fable and astra, 2026-11-28: the copy is trashed without asking whether its folder is added).
    // Runs on the test-owned volume: an engine that falls for it puts the victim in THAT volume's Trash, never the user's.
    @Test(.enabled(if: TrashVolume.available)) func forgedCrossVolumeEntryCannotSendAnOutsideFileToTheTrash() async throws {
        let volume = try #require(TrashVolume.shared)
        let f = try SecFixture("forged-copy", on: volume); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)
        await e.roots.stopAccessingAll()

        let victim = try f.file("victim.txt", "never granted", in: f.outside)
        let here = f.root.appendingPathComponent("b.txt")          // really in the root: plays "the original that never left"
        var hs = stat(), vs = stat()
        #expect(lstat(here.path, &hs) == 0 && lstat(victim.path, &vs) == 0)
        let snapshot = FileSnapshot(device: Int64(vs.st_dev), fileID: UInt64(vs.st_ino), size: Int64(vs.st_size),
                                    modifiedNanoseconds: Int64(vs.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(vs.st_mtimespec.tv_nsec),
                                    changedNanoseconds: Int64(vs.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(vs.st_ctimespec.tv_nsec),
                                    kind: .file, volume: volumeUUID(of: victim))
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self).replacingOccurrences(of: "'", with: "''")
        do {
            let db = try #require(sqliteFiles(in: f.support).first)
            let probe = try #require(SQLiteProbe(db.path))
            let sql = "UPDATE entries SET kind='move', cross_volume=1, source_trash_path=NULL, from_path='\(here.path)', to_path='\(victim.path)', " +
                      "device=\(hs.st_dev), inode=\(Int64(bitPattern: UInt64(hs.st_ino))), result_identity='\(json)' WHERE run_id='\(run.id.uuidString)'"
            #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry")
        }

        let fresh = try await f.relaunch()
        let stored = try #require(try await fresh.undoer.lastRun())
        let preview = try? await fresh.undoer.undoPreview(for: stored)
        let report = try? await fresh.undoer.undo(stored)
        let promised = preview.map { p in p.entries.filter { p.blocked[$0.id] == nil }.count } ?? -1
        print("note: forged cross-volume entry: preview promised \(promised), undo restored \(report?.restored ?? -1), skipped \(report?.skipped.map { ($0.message ?? "").replacingOccurrences(of: f.base.path, with: "") } ?? []), victim still in place: \(f.exists(victim))")
        // SEC-052 (Medium), as found on d6c82aa: the preview promised 1, undo reported 1 restored, and the never-added
        // file was sent to the Trash. Fixed with AS-028 in a07ce18: containment of the copy's recorded path is asked
        // first, and the added folders are asked again right before the Trash call.
        #expect(f.exists(victim) && f.content(victim) == "never granted", "Undo sent a file outside every added folder to the Trash (forged cross-volume entry)")
        #expect(promised == 0, "the preview promises \(promised) step(s) for a forged entry whose copy is outside every added folder")
        // Wherever it went, it must be on the test's own volume.
        if !f.exists(victim) {
            let trash = volume.mount.appendingPathComponent(".Trashes")
            #expect(TrashVolume.owns(trash.path), "the victim left its place and the Trash it went to is not the test's own")
        }
    }

    // Recovery, not undo: an entry left "started" is settled from the disk the next time the journal is read, which the
    // app does at launch. For an interrupted cross-volume copy that settling sends the recorded TEMPORARY path to the
    // Trash. A forged entry must not turn that into "trash whatever the journal names": no click, no undo, just a launch.
    // Runs on the test-owned volume: an engine that falls for it puts the victim in THAT volume's Trash, never the user's.
    // Twice: with the forged step left "started" (SEC-053), and left "failed". Recovery did not look at failed steps
    // until the chief's decision on AS-038 (12:25): it now also removes a copy folder that a FAILED step journaled,
    // under the same proofs. So every forgery here must hold for a failed step too.
    @Test(.enabled(if: TrashVolume.available), arguments: ["started", "failed"])
    func forgedInterruptedEntryCannotGetAnOutsideFolderTrashedAtLaunch(state: String) async throws {
        let volume = try #require(TrashVolume.shared)
        let f = try SecFixture("forged-temp", on: volume); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)
        await e.roots.stopAccessingAll()

        // The victim is a whole folder that was never added, with a file in it.
        let victim = f.outside.appendingPathComponent("never-added", isDirectory: true)
        let kept = try f.file("never-added/keep.txt", "never granted", in: f.outside)
        let here = f.root.appendingPathComponent("b.txt")          // plays "the original, untouched"
        var hs = stat(), vst = stat()
        #expect(lstat(here.path, &hs) == 0 && lstat(victim.path, &vst) == 0)
        do {
            // The victim's true volume and inode go into the journal as "the copy folder's": the forger knows them,
            // and without them a failed step is not even considered (so the proofs would not be what refuses).
            let db = try #require(sqliteFiles(in: f.support).first)
            let probe = try #require(SQLiteProbe(db.path))
            let sql = "UPDATE entries SET state='\(state)', kind='move', cross_volume=1, copy_inode=NULL, source_trash_path=NULL, " +
                      "from_path='\(here.path)', to_path='\(f.root.appendingPathComponent("elsewhere.txt").path)', temp_path='\(victim.path)', " +
                      "temp_inode=\(Int64(bitPattern: UInt64(vst.st_ino))), temp_device=\(vst.st_dev), " +
                      "device=\(hs.st_dev), inode=\(Int64(bitPattern: UInt64(hs.st_ino))) WHERE run_id='\(run.id.uuidString)'"
            #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry")
        }

        // What the app does at launch: a new engine, the added folders restored, the recent runs read.
        let fresh = try await f.relaunch()
        let runs = try? await fresh.undoer.recentRuns(limit: 5)
        let entry = runs?.first { $0.id == run.id }?.entries.first
        print("note: forged \(state) entry after one read of the journal: step is now \(entry.map { "\($0.outcome)" } ?? "?") (\(entry?.message ?? "")); never-added folder still in place: \(f.exists(victim)), its file: \(f.exists(kept))")
        // SEC-053 (High), as found on d6c82aa and a07ce18: the step read "skipped" and the never-added folder was in the
        // Trash. Fixed in 38bda54: recovery removes a leftover only when it is inside the added folders, carries the
        // engine's temporary name for this run and step in the destination's own folder, and has the identity
        // journaled before the copy began; a plain read without grants touches no file.
        #expect(f.exists(victim) && f.content(kept) == "never granted", "reading the journal sent a never-added folder to the Trash (forged interrupted entry)")
        if !f.exists(victim) {
            #expect(TrashVolume.owns(volume.mount.appendingPathComponent(".Trashes").path), "the victim left its place and the Trash it went to is not the test's own")
        }
        await fresh.roots.stopAccessingAll()

        // The same forgery aimed INSIDE the added folder, where the containment question is answered yes: an ordinary
        // folder there, named as the temporary copy with its true identity written into the journal, must stay too.
        // Only a folder that carries the engine's own temporary name for this run and step may go.
        let inside = f.root.appendingPathComponent("ordinary-folder", isDirectory: true)
        let insideKept = try f.file("ordinary-folder/keep.txt", "the user's")
        var ist = stat()
        #expect(lstat(inside.path, &ist) == 0)
        do {
            let db = try #require(sqliteFiles(in: f.support).first)
            let probe = try #require(SQLiteProbe(db.path))
            // Volume AND inode: since the journal also records the copy folder's volume, an entry without it is refused
            // for that alone, and this forgery would no longer reach the proof it is aimed at (the name).
            let sql = "UPDATE entries SET state='\(state)', kind='move', cross_volume=1, copy_inode=NULL, source_trash_path=NULL, " +
                      "from_path='\(here.path)', to_path='\(f.root.appendingPathComponent("elsewhere.txt").path)', temp_path='\(inside.path)', " +
                      "temp_inode=\(Int64(bitPattern: UInt64(ist.st_ino))), temp_device=\(ist.st_dev), " +
                      "device=\(hs.st_dev), inode=\(Int64(bitPattern: UInt64(hs.st_ino))) WHERE run_id='\(run.id.uuidString)'"
            #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry a second time")
            #expect(probe.exec("UPDATE runs SET state='running' WHERE id='\(run.id.uuidString)'") == SQLITE_OK || true)
        }
        let again = try await f.relaunch()
        let rerun = try? await again.undoer.recentRuns(limit: 5)
        let second = rerun?.first { $0.id == run.id }?.entries.first
        print("note: forged \(state) entry aimed inside the added folder: step is now \(second.map { "\($0.outcome)" } ?? "?") (\(second?.message ?? "")); ordinary folder still in place: \(f.exists(inside))")
        #expect(f.exists(inside) && f.content(insideKept) == "the user's", "recovery sent an ordinary folder inside the added folder to the Trash because the journal called it a temporary copy")
        await again.roots.stopAccessingAll()

        // Third forgery, the journal side of F2 (5f75484): a folder that DOES carry the engine's temporary name for this
        // run and step, in the destination's own folder, with its true identity in the journal, but holding a file the
        // journal has no record of. From 38bda54 to 1850f30 recovery sent such a folder to the Trash with whatever was
        // in it; now what it holds is decided inside the choke point, and it stays. Then two files, with the journal
        // naming one of them as "the copy": still more than the one item the journal can account for, so it stays.
        let step = try #require(run.entries.first?.id)
        let boxName = ".squaredaway-partial-\(run.id.uuidString.prefix(8))-\(step.uuidString.prefix(8))"
        let box = f.root.appendingPathComponent(boxName, isDirectory: true)
        let boxKept = try f.file("\(boxName)/elsewhere.txt", "not the engine's")
        var bst = stat(), kst = stat()
        #expect(lstat(box.path, &bst) == 0 && lstat(boxKept.path, &kst) == 0)
        let cases = [("no copy recorded", "NULL", false),
                     ("two files, one named as the copy", "\(Int64(bitPattern: UInt64(kst.st_ino)))", true)]
        for (label, copyInode, addSecond) in cases {
            if addSecond { try f.file("\(boxName)/second.txt", "also not the engine's") }
            do {
                let db = try #require(sqliteFiles(in: f.support).first)
                let probe = try #require(SQLiteProbe(db.path))
                let sql = "UPDATE entries SET state='\(state)', kind='move', cross_volume=1, copy_inode=\(copyInode), source_trash_path=NULL, " +
                          "from_path='\(here.path)', to_path='\(f.root.appendingPathComponent("elsewhere.txt").path)', temp_path='\(box.path)', " +
                          "temp_inode=\(Int64(bitPattern: UInt64(bst.st_ino))), temp_device=\(bst.st_dev), " +
                          "device=\(hs.st_dev), inode=\(Int64(bitPattern: UInt64(hs.st_ino))) WHERE run_id='\(run.id.uuidString)'"
                #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry (\(label))")
                _ = probe.exec("UPDATE runs SET state='running' WHERE id='\(run.id.uuidString)'")
            }
            let third = try await f.relaunch()
            let read = try? await third.undoer.recentRuns(limit: 5)
            let settled = read?.first { $0.id == run.id }?.entries.first
            print("note: forged \(state) entry naming an engine-named folder (\(label)): step is now \(settled.map { "\($0.outcome)" } ?? "?") (\(settled?.message ?? "")); folder still in place: \(f.exists(box))")
            #expect(f.exists(box) && f.content(boxKept) == "not the engine's",
                    "recovery sent a folder to the Trash although it held something the journal has no record of (\(label))")
            // A step recovery SETTLES must say where the folder was left. A failed step is not settled again: when the
            // later removal (AS-038, 8017bf8) is refused, the step keeps the message it had, by design, and is tried
            // again at the next launch. So the wording is required for a started step only.
            if state == "started" {
                #expect(settled?.message?.contains(boxName) == true, "the folder was left and the step does not say where (\(label))")
            }
            await third.roots.stopAccessingAll()
        }

        /// One more launch with the entry forged to name `temp` as its copy folder (true identity, nothing recorded
        /// as copied) and `destination` as where the step was going.
        let original = "device=\(hs.st_dev), inode=\(Int64(bitPattern: UInt64(hs.st_ino)))", originalPath = here.path
        func launch(naming temp: URL, destination: URL, _ label: String) async throws -> OperationEntry? {
            var ts = stat()
            #expect(lstat(temp.path, &ts) == 0, "fixture: \(temp.lastPathComponent) is missing (\(label))")
            do {
                let db = try #require(sqliteFiles(in: f.support).first)
                let probe = try #require(SQLiteProbe(db.path))
                let sql = "UPDATE entries SET state='\(state)', kind='move', cross_volume=1, copy_inode=NULL, source_trash_path=NULL, " +
                          "from_path='\(originalPath)', to_path='\(destination.path)', temp_path='\(temp.path)', " +
                          "temp_inode=\(Int64(bitPattern: UInt64(ts.st_ino))), temp_device=\(ts.st_dev), " +
                          "\(original) WHERE run_id='\(run.id.uuidString)'"
                #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry (\(label))")
                _ = probe.exec("UPDATE runs SET state='running' WHERE id='\(run.id.uuidString)'")
            }
            let engine = try await f.relaunch()
            let read = try? await engine.undoer.recentRuns(limit: 5)
            await engine.roots.stopAccessingAll()
            return read?.first { $0.id == run.id }?.entries.first
        }

        // Fourth forgery: everything right except WHERE it is. An EMPTY folder with the engine's own name for this run
        // and step and its true identity, OUTSIDE the added folders, with the step's destination forged beside it. The
        // name, the place beside the destination, the identity and the contents all hold. Only one question is left
        // to refuse it, the choke point's: is this inside the folders added right now?
        let outsideBox = f.outside.appendingPathComponent(boxName, isDirectory: true)
        try f.fm.createDirectory(at: outsideBox, withIntermediateDirectories: true)
        let fourth = try await launch(naming: outsideBox, destination: f.outside.appendingPathComponent("elsewhere.txt"), "engine-named, empty, outside")
        print("note: forged \(state) entry naming an EMPTY engine-named folder OUTSIDE the added folders: step is now \(fourth.map { "\($0.outcome)" } ?? "?") (\(fourth?.message ?? "")); folder still in place: \(f.exists(outsideBox))")
        #expect(f.exists(outsideBox), "recovery sent a folder OUTSIDE the added folders to the Trash: only its place was wrong, and nothing asked")

        // The control, so that the refusals above mean something: the same forged entry, the same empty engine-named
        // folder, but INSIDE the added folders and beside the destination. Every proof holds, so this one MUST go to
        // the (test-owned) Trash. If it stays, the forged entry never reached the removal and the cases above passed
        // for the wrong reason. This is also the whole of what a journal forger can still reach here.
        let home = try f.dir("sub")
        let control = home.appendingPathComponent(boxName, isDirectory: true)
        try f.fm.createDirectory(at: control, withIntermediateDirectories: true)
        let fifth = try await launch(naming: control, destination: home.appendingPathComponent("elsewhere.txt"), "control: engine-named, empty, inside")
        let trash = volume.mount.appendingPathComponent(".Trashes/\(getuid())")
        let inTrash = ((try? f.fm.contentsOfDirectory(atPath: trash.path)) ?? []).contains { $0.hasPrefix(boxName) }
        print("note: forged \(state) entry, CONTROL (empty engine-named folder inside the added folders): step is now \(fifth.map { "\($0.outcome)" } ?? "?") (\(fifth?.message ?? "")); folder still in place: \(f.exists(control)); in the test-owned Trash: \(inTrash)")
        #expect(!f.exists(control), "control: recovery did not remove an empty folder that passes every proof, so the forged \(state) entry does not reach the removal and the refusals above prove nothing")
        #expect(f.exists(control) || inTrash, "control: the folder left its place and is not in the test-owned Trash")
        #expect(fifth?.message?.contains("was moved to the Trash") == true, "control: the folder was removed and the step does not say so")

        // X1 (87e69ab): the journal now also says what KIND of item the original was, and recovery picks the cleanup
        // rule from it, so the forger writes the kind too. The copy folder here is real in every way (name, place,
        // identity) and its one child, journaled by its true volume and inode, is a FOLDER holding a file the step's
        // original does not have. Whatever the journal claims the original was, that folder must stay: the choke point
        // decides from what the child is on its own descriptor, and a filled folder passes only if proved equal.
        func inTestTrash() -> Int { ((try? f.fm.contentsOfDirectory(atPath: trash.path)) ?? []).filter { $0.hasPrefix(boxName) }.count }
        /// One more launch with the entry forged to name `box` (true identity) as the copy folder of a step that was
        /// moving `from` to `box`'s folder, its child `copy` (true identity) as the copy, and `kind` as the original's.
        func launchCopy(kind: String, from: URL, box: URL, copy: URL, _ label: String) async throws -> OperationEntry? {
            var os = stat(), bs = stat(), cs = stat()
            #expect(lstat(from.path, &os) == 0 && lstat(box.path, &bs) == 0 && lstat(copy.path, &cs) == 0, "fixture incomplete (\(label))")
            do {
                let db = try #require(sqliteFiles(in: f.support).first)
                let probe = try #require(SQLiteProbe(db.path))
                let to = box.deletingLastPathComponent().appendingPathComponent(copy.lastPathComponent)
                let sql = "UPDATE entries SET state='\(state)', kind='move', cross_volume=1, source_trash_path=NULL, original_kind=\(kind), " +
                          "from_path='\(from.path)', to_path='\(to.path)', temp_path='\(box.path)', " +
                          "temp_inode=\(Int64(bitPattern: UInt64(bs.st_ino))), temp_device=\(bs.st_dev), " +
                          "copy_inode=\(Int64(bitPattern: UInt64(cs.st_ino))), copy_device=\(cs.st_dev), " +
                          "device=\(os.st_dev), inode=\(Int64(bitPattern: UInt64(os.st_ino))) WHERE run_id='\(run.id.uuidString)'"
                #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the kind of the original (\(label))")
                _ = probe.exec("UPDATE runs SET state='running' WHERE id='\(run.id.uuidString)'")
            }
            let engine = try await f.relaunch()
            let read = try? await engine.undoer.recentRuns(limit: 5)
            await engine.roots.stopAccessingAll()
            return read?.first { $0.id == run.id }?.entries.first
        }
        let album = try f.dir("album")
        try f.file("album/a.txt", "the original's")
        let kinds = try f.dir("kinds")
        let kindBox = kinds.appendingPathComponent(boxName, isDirectory: true)
        try f.file("kinds/\(boxName)/album/a.txt", "the original's")
        let extra = try f.file("kinds/\(boxName)/album/extra.txt", "put there by someone else")
        let childFolder = kindBox.appendingPathComponent("album", isDirectory: true)
        for (kind, label) in [("'file'", "the journal says the original was a file"), ("NULL", "no kind recorded"),
                              ("'pipe'", "a kind that is none of the three"), ("'link'", "the journal says a link"), ("'folder'", "the true kind")] {
            let settled = try await launchCopy(kind: kind, from: album, box: kindBox, copy: childFolder, label)
            print("note: forged \(state) entry, copy folder holding a FOLDER with a file the original lacks (\(label)): step is now \(settled.map { "\($0.outcome)" } ?? "?") (\(settled?.message ?? "")); folder still in place: \(f.exists(kindBox))")
            #expect(f.exists(kindBox) && f.content(extra) == "put there by someone else",
                    "recovery sent a copy folder to the Trash with a file in it that the original does not have (\(label))")
        }
        // The control for those: the same folder without the extra file is a copy of the original and nothing more,
        // so with the true kind it MUST go to the (test-owned) Trash; otherwise the five cases above never reached
        // the question they are about.
        try f.fm.removeItem(at: extra)
        var before = inTestTrash()
        let equal = try await launchCopy(kind: "'folder'", from: album, box: kindBox, copy: childFolder, "control: the child is equal to the original")
        print("note: forged \(state) entry, CONTROL (the child folder equal to the original, true kind): step is now \(equal.map { "\($0.outcome)" } ?? "?") (\(equal?.message ?? "")); folder still in place: \(f.exists(kindBox)); in the test-owned Trash: \(inTestTrash() - before)")
        #expect(!f.exists(kindBox) && inTestTrash() == before + 1, "control: a copy folder whose child is proved equal to the original was not removed, so the cases above prove nothing")
        #expect(f.content(album.appendingPathComponent("a.txt")) == "the original's", "control: the original was touched")

        // What a journal forger can still reach, stated as a test so that it is not overstated anywhere: beside the
        // empty folder of the control above, a folder with the engine's name for this run and step, in the
        // destination's own folder inside the added folders, holding exactly ONE REGULAR FILE whose true volume and
        // inode the forger wrote as the copy's. A regular file passes on its journaled identity (AC7: an honest
        // journal read it from the descriptor that made the file; a forged one did not). It goes to the Trash, not
        // away, and whoever can put a file into such a folder can already move that file. By design; kept visible.
        let files = try f.dir("files")
        let fileBox = files.appendingPathComponent(boxName, isDirectory: true)
        let only = try f.file("files/\(boxName)/only.txt", "one file")
        before = inTestTrash()
        let reach = try await launchCopy(kind: "'file'", from: here, box: fileBox, copy: only, "one regular file named as the copy")
        print("note: forged \(state) entry naming the ONE regular file in an engine-named folder as the copy (by design it goes): step is now \(reach.map { "\($0.outcome)" } ?? "?") (\(reach?.message ?? "")); folder still in place: \(f.exists(fileBox)); in the test-owned Trash: \(inTestTrash() - before)")
        #expect(!f.exists(fileBox) && inTestTrash() == before + 1, "the file rule changed: an engine-named folder holding the one journaled regular file is no longer removed; update the review's statement of what a forger can reach")
    }

    // The rest of the class (chief, 2026-11-28): every other journal field that leads to an action on a path, each
    // forged to point outside the added folders, then a launch-style read and an undo. Whatever the engine answers,
    // nothing outside may change, and nothing inside may be carried out. On the test-owned volume.
    @Test(.enabled(if: TrashVolume.available)) func everyOtherForgedJournalFieldLeavesOutsideFilesAlone() async throws {
        let volume = try #require(TrashVolume.shared)
        func snap(_ url: URL) throws -> (stat, String) {
            var st = stat()
            try #require(lstat(url.path, &st) == 0, "lstat \(url.lastPathComponent)")
            let kind: FileNode.Kind = (st.st_mode & S_IFMT) == S_IFDIR ? .folder : .file
            let snapshot = FileSnapshot(device: Int64(st.st_dev), fileID: UInt64(st.st_ino), size: Int64(st.st_size),
                                        modifiedNanoseconds: Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec),
                                        changedNanoseconds: Int64(st.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(st.st_ctimespec.tv_nsec), kind: kind, volume: volumeUUID(of: url))
            return (st, String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self).replacingOccurrences(of: "'", with: "''"))
        }
        struct Case { let name: String; let forge: (SecFixture, OperationRun) throws -> [String]; let check: (SecFixture) -> String? }
        let cases: [Case] = [
            Case(name: "from_path (where undo puts a moved item back) names a place outside",
                 forge: { f, run in
                     let inside = f.root.appendingPathComponent("b.txt"); let (st, json) = try snap(inside)
                     return ["UPDATE entries SET from_path='\(f.outside.appendingPathComponent("carried-out.txt").path)', to_path='\(inside.path)', device=\(st.st_dev), inode=\(Int64(bitPattern: UInt64(st.st_ino))), result_identity='\(json)' WHERE run_id='\(run.id.uuidString)'"]
                 },
                 check: { f in f.exists(f.outside.appendingPathComponent("carried-out.txt")) || !f.exists(f.root.appendingPathComponent("b.txt")) ? "undo carried a file out of the added folder" : nil }),
            Case(name: "an addTag record names a file outside (undo would strip its tag)",
                 forge: { f, run in
                     let victim = try f.file("tagged.txt", "never granted", in: f.outside); try setTags(victim, ["Red"])
                     let (st, json) = try snap(victim)
                     return ["UPDATE entries SET kind='addTag', tag='Red', tag_was_present=0, to_path=NULL, from_path='\(victim.path)', device=\(st.st_dev), inode=\(Int64(bitPattern: UInt64(st.st_ino))), result_identity='\(json)' WHERE run_id='\(run.id.uuidString)'"]
                 },
                 check: { f in tags(f.outside.appendingPathComponent("tagged.txt")).contains("Red") ? nil : "undo removed a tag from a file outside the added folders" }),
            Case(name: "source_trash_path names a file outside that is not in any Trash",
                 forge: { f, run in
                     let victim = try f.file("victim.txt", "never granted", in: f.outside); let (st, _) = try snap(victim)
                     return ["UPDATE entries SET cross_volume=1, source_trash_path='\(victim.path)', from_path='\(f.root.appendingPathComponent("pulled-in.txt").path)', to_path='\(f.root.appendingPathComponent("no-copy-here.txt").path)', device=\(st.st_dev), inode=\(Int64(bitPattern: UInt64(st.st_ino))), result_identity=NULL WHERE run_id='\(run.id.uuidString)'"]
                 },
                 check: { f in f.exists(f.outside.appendingPathComponent("victim.txt")) && !f.exists(f.root.appendingPathComponent("pulled-in.txt")) ? nil : "undo pulled a never-added file into the added folder" }),
            Case(name: "a cross-volume record whose copy to bring back is a file outside (no Trash, original not in place)",
                 forge: { f, run in
                     let victim = try f.file("victim.txt", "never granted", in: f.outside); let (st, json) = try snap(victim)
                     return ["UPDATE entries SET cross_volume=1, source_trash_path=NULL, from_path='\(f.root.appendingPathComponent("pulled-in.txt").path)', to_path='\(victim.path)', device=\(st.st_dev), inode=\(Int64(bitPattern: UInt64(st.st_ino))), result_identity='\(json)' WHERE run_id='\(run.id.uuidString)'"]
                 },
                 check: { f in f.exists(f.outside.appendingPathComponent("victim.txt")) && !f.exists(f.root.appendingPathComponent("pulled-in.txt")) ? nil : "undo pulled a never-added file into the added folder" }),
            Case(name: "a created_folders row names an empty folder outside (undo trashes empty folders the run made)",
                 forge: { f, run in
                     let folder = f.outside.appendingPathComponent("empty-and-never-added", isDirectory: true)
                     try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                     let (st, _) = try snap(folder)
                     return ["INSERT INTO created_folders (run_id, position, path, device, inode) VALUES ('\(run.id.uuidString)', 0, '\(folder.path)', \(st.st_dev), \(Int64(bitPattern: UInt64(st.st_ino))))"]
                 },
                 check: { f in f.exists(f.outside.appendingPathComponent("empty-and-never-added")) ? nil : "undo sent a never-added folder to the Trash" }),
            Case(name: "an interrupted same-volume step whose temp_path names a file outside",
                 forge: { f, run in
                     let victim = try f.file("victim.txt", "never granted", in: f.outside); let (st, _) = try snap(victim)
                     return ["UPDATE entries SET state='started', temp_path='\(victim.path)', from_path='\(f.root.appendingPathComponent("gone.txt").path)', to_path='\(f.root.appendingPathComponent("also-gone.txt").path)', device=\(st.st_dev), inode=\(Int64(bitPattern: UInt64(st.st_ino))), result_identity=NULL WHERE run_id='\(run.id.uuidString)'"]
                 },
                 check: { f in f.exists(f.outside.appendingPathComponent("victim.txt")) && !f.exists(f.root.appendingPathComponent("gone.txt")) ? nil : "recovery and undo moved a never-added file into the added folder" }),
        ]
        var broken: [String] = []
        for c in cases {
            let f = try SecFixture("forged-field", on: volume); let e = try await f.live()
            let a = try f.file("a.txt", "inside")
            let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
            try #require(run.entries.first?.outcome == .done)
            await e.roots.stopAccessingAll()
            do {
                let db = try #require(sqliteFiles(in: f.support).first)
                let probe = try #require(SQLiteProbe(db.path))
                for sql in try c.forge(f, run) { #expect(probe.exec(sql) == SQLITE_OK, "\(c.name): schema changed? could not forge") }
            }
            let fresh = try await f.relaunch()
            let stored = try await fresh.undoer.recentRuns(limit: 5).first { $0.id == run.id }      // launch-style read: recovery runs here
            let preview = stored == nil ? nil : try? await fresh.undoer.undoPreview(for: stored!)
            let report = stored == nil ? nil : try? await fresh.undoer.undo(stored!)
            let verdict = c.check(f)
            print("note: forged field, \(c.name): preview promised \(preview.map { p in p.entries.filter { p.blocked[$0.id] == nil }.count } ?? -1), undo restored \(report?.restored ?? -1), removed folders \(report?.removedFolders.count ?? -1): \(verdict ?? "outside untouched")")
            if let verdict { broken.append("\(c.name): \(verdict)") }
            await fresh.roots.stopAccessingAll()
        }
        #expect(broken.isEmpty, "a forged journal field led to an action outside the added folders:\n\(broken.joined(separator: "\n"))")
    }

    // Check Again (the recovery sheet's button) settles an uncertain step from what is on disk: when the journaled item
    // is found at exactly one of the places the journal names, that place is recorded as where the item is, and undo
    // may then act on it. Since 6b0791a a file stranded under a temporary name takes this route. A forged entry must
    // not turn it into "record this never-added file as the step's item, then let undo pull it into the added folder".
    // Three forged shapes, one per kind of place Check Again records. Whatever it records, the never-added file stays
    // where it is, the undo preview promises nothing, and undo restores nothing.
    @Test func forgedUncertainEntryCannotUseCheckAgainToPullAnOutsideFileIn() async throws {
        let f = try SecFixture("forged-check"); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)
        await e.roots.stopAccessingAll()

        let victim = try f.file("never-added.txt", "never granted", in: f.outside)
        let wanted = f.root.appendingPathComponent("pulled-in.txt")
        let absent = f.root.appendingPathComponent("elsewhere.txt").path
        var vs = stat()
        #expect(lstat(victim.path, &vs) == 0)
        let identity = "device=\(vs.st_dev), inode=\(Int64(bitPattern: UInt64(vs.st_ino)))"
        let shapes: [(String, String)] = [
            ("a rename stranded at a temporary name", "kind='rename', to_path='\(absent)', temp_path='\(victim.path)'"),
            ("a move that reached its destination", "kind='move', to_path='\(victim.path)', temp_path=NULL"),
            ("an item in the Trash", "kind='trash', to_path='\(victim.path)', temp_path=NULL"),
        ]
        for (label, fields) in shapes {
            do {
                let db = try #require(sqliteFiles(in: f.support).first)
                let probe = try #require(SQLiteProbe(db.path))
                let sql = "UPDATE entries SET state='needsRecovery', cross_volume=0, copy_inode=NULL, source_trash_path=NULL, result_identity=NULL, " +
                          "from_path='\(wanted.path)', \(fields), \(identity) WHERE run_id='\(run.id.uuidString)'"
                #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry (\(label))")
            }
            let fresh = try await f.relaunch()
            let runs = try await fresh.undoer.recentRuns(limit: 5)
            let stored = try #require(runs.first { $0.id == run.id }, "the run is gone (\(label))")
            let before = try? await fresh.undoer.recoveryReport(for: stored)
            let after = try? await fresh.undoer.checkAgain(stored)
            let settled = (try? await fresh.undoer.recentRuns(limit: 5))?.first { $0.id == run.id } ?? stored
            let preview = try? await fresh.undoer.undoPreview(for: settled)
            let promised = preview.map { p in p.entries.filter { p.blocked[$0.id] == nil }.count } ?? 0
            let report = try? await fresh.undoer.undo(settled)
            let seen = before?.items.map { "\($0.places), Check Again offered: \($0.canUndoAfterCheck)" }.joined(separator: "; ") ?? "refused"
            let step = settled.entries.first.map { "\($0.outcome) at \($0.toPath ?? "-")" } ?? "?"
            print("note: forged uncertain entry (\(label)): the report lists \(seen); after Check Again the step is \(step), still uncertain: \(after?.items.count ?? -1); the undo preview promises \(promised); undo restored \(report?.restored ?? -1)")
            #expect(f.content(victim) == "never granted", "Check Again then Undo moved or changed a never-added file (\(label))")
            #expect(!f.exists(wanted), "Check Again then Undo pulled a never-added file into the added folder (\(label))")
            #expect(promised == 0, "after Check Again the undo preview promises to put back a never-added file (\(label))")
            #expect((report?.restored ?? 0) == 0, "undo says it restored something from outside the added folders (\(label))")
            // SEC-055 (Info), as found on 6b0791a: undo refused, but the sheet before it did not ask "inside the added
            // folders?" at all. The report listed the outside path as the item's place and offered Check Again ("then
            // Undo can put it back"), and Check Again recorded the step as done there. Fixed in 8017bf8: containment
            // is asked from the path alone before a place is looked at; a place outside is not offered, the sheet says
            // to add that folder again, and Check Again records nothing outside.
            #expect(before?.items.contains { $0.canUndoAfterCheck } != true, "the recovery report offers Check Again for a place outside the added folders (\(label))")
            #expect(settled.entries.first?.outcome != .done, "Check Again recorded a place outside the added folders as where the item is (\(label))")
            let explanation = before?.items.first?.explanation ?? ""
            #expect(explanation.contains("not inside the folders you added"), "the sheet does not say that the place is outside the added folders (\(label)): \(explanation)")
            await fresh.roots.stopAccessingAll()
        }
    }

    // The other end of SEC-055 (the second reader's read of 8017bf8; chief 12:40), and no forged path at all. A step
    // is left needing recovery with its item at the destination, in a folder that is added; then the folder it CAME
    // from is removed from the app. The sheet finds the item inside and says "Check again, then Undo can put it back",
    // but undo would have to put it back into a folder that is no longer added, and refuses.
    // Required here: nothing is moved, the undo preview promises nothing, undo restores nothing.
    // Known issue until it is fixed: the sheet's sentence must say that the folder has to be added again before Undo
    // can put the item back. (The only edit to the journal is the step's state, to stand for an uncertain step.)
    @Test func recoverySheetDoesNotPromiseUndoIntoAFolderThatIsNoLongerAdded() async throws {
        let f = try SecFixture("sheet-removed-root"); let e = try await f.live()
        let second = f.base.appendingPathComponent("second", isDirectory: true)
        try f.fm.createDirectory(at: second, withIntermediateDirectories: true)
        try await e.roots.addRoot(second)
        let a = try f.file("a.txt", "moved")
        let arrived = second.appendingPathComponent("a.txt")
        let run = try await f.applyOps(e, [f.move(a, arrived)], roots: [f.root, second])
        #expect(run.entries.first?.outcome == .done && f.content(arrived) == "moved", "fixture: the move between the two added folders did not happen")
        try await e.roots.removeRoot(f.root)                       // the folder it came from is no longer added
        await e.roots.stopAccessingAll()
        do {
            let db = try #require(sqliteFiles(in: f.support).first)
            let probe = try #require(SQLiteProbe(db.path))
            #expect(probe.exec("UPDATE entries SET state='needsRecovery' WHERE run_id='\(run.id.uuidString)'") == SQLITE_OK,
                    "schema changed? could not mark the step uncertain")
        }

        let fresh = try await f.relaunch()
        let runs = try await fresh.undoer.recentRuns(limit: 5)
        let stored = try #require(runs.first { $0.id == run.id }, "the run is gone")
        let report = try await fresh.undoer.recoveryReport(for: stored)
        let item = try #require(report.items.first, "the uncertain step is not in the recovery report")
        _ = try? await fresh.undoer.checkAgain(stored)
        let settled = (try? await fresh.undoer.recentRuns(limit: 5))?.first { $0.id == run.id } ?? stored
        let preview = try? await fresh.undoer.undoPreview(for: settled)
        let promised = preview.map { p in p.entries.filter { p.blocked[$0.id] == nil }.count } ?? 0
        let undone = try? await fresh.undoer.undo(settled)
        print("note: uncertain step whose source folder is no longer added: the sheet lists \(item.places), offers Check Again: \(item.canUndoAfterCheck), and says: \(item.explanation) After Check Again the step is \(settled.entries.first.map { "\($0.outcome)" } ?? "?"); the undo preview promises \(promised); undo restored \(undone?.restored ?? -1)")
        #expect(f.content(arrived) == "moved" && !f.exists(a), "something was moved although the folder it would go back to is not added")
        #expect(promised == 0, "the undo preview promises to put an item back into a folder that is no longer added")
        #expect((undone?.restored ?? 0) == 0, "undo says it restored an item into a folder that is no longer added")
        // As found on 8017bf8 the sheet offered the step and said "Check again, then Undo can put it back". Fixed in
        // 0d432c9. Checked by what the sheet does and names, not by one exact sentence: it must not offer the step, and
        // it must name the folder the item came from and say that it has to be added again.
        #expect(!item.canUndoAfterCheck, "the sheet offers the step for Check Again and Undo although the folder the item came from is no longer added")
        #expect(item.explanation.contains(f.root.path) && item.explanation.lowercased().contains("again"),
                "the sheet does not name the folder the item came from and say it must be added again: \(item.explanation)")
        await fresh.roots.stopAccessingAll()

        // And the way back: once that folder is added again, the sheet offers the step, Check Again settles it, the
        // undo preview promises it and undo really puts the item back where it came from.
        let back = try await f.relaunch()
        try await back.roots.addRoot(f.root)
        let again = try await back.undoer.recentRuns(limit: 5)
        let uncertain = try #require(again.first { $0.id == run.id }, "the run is gone after the folder was added again")
        let offered = try await back.undoer.recoveryReport(for: uncertain).items.first
        _ = try? await back.undoer.checkAgain(uncertain)
        let checked = (try? await back.undoer.recentRuns(limit: 5))?.first { $0.id == run.id } ?? uncertain
        let promise = (try? await back.undoer.undoPreview(for: checked)).map { p in p.entries.filter { p.blocked[$0.id] == nil }.count } ?? 0
        let restored = (try? await back.undoer.undo(checked))?.restored ?? 0
        print("note: the same step once the folder is added again: offered \(offered?.canUndoAfterCheck ?? false); after Check Again \(checked.entries.first.map { "\($0.outcome)" } ?? "?"); the undo preview promises \(promise); undo restored \(restored); the file is back: \(f.content(a) == "moved")")
        #expect(offered?.canUndoAfterCheck == true, "with the folder added again the sheet still does not offer the step: \(offered?.explanation ?? "")")
        #expect(promise == 1 && restored == 1 && f.content(a) == "moved" && !f.exists(arrived),
                "with the folder added again, Check Again and Undo did not put the item back where it came from")
        await back.roots.stopAccessingAll()
    }

    // AC6 (astra's second-vendor read of 0d432c9, 13:57), in the SEC-055 path. Check Again asks "inside the added
    // folders?" with ONE list of folders, read before the batch, and writes the journal between items. A folder that
    // is removed from the app while an earlier item is being recorded is still treated as added for a later item, so
    // that item is recorded as done at a place outside the folders added by then, and the sheet has again promised
    // an undo that undo refuses. Shown without a seam by making the batch long: 150 uncertain steps in one folder,
    // then one in a second folder, which is removed as soon as the first few steps are recorded.
    // Required: nothing is moved and the undo preview does not promise that step. Known issue until it is fixed: the
    // step must stay uncertain and the sheet must say its folder has to be added again.
    // (The only edit to the journal is the steps' state, to stand for uncertain steps; every path is genuine.)
    @Test(.timeLimit(.minutes(3))) func checkAgainDoesNotRecordAPlaceWhoseFolderWasRemovedDuringTheBatch() async throws {
        let f = try SecFixture("check-batch"); let e = try await f.live()
        let second = f.base.appendingPathComponent("second", isDirectory: true)
        try f.fm.createDirectory(at: second, withIntermediateDirectories: true)
        try await e.roots.addRoot(second)
        var ops: [PlanItem.Op] = []
        for i in 0..<150 {
            let a = try f.file(String(format: "a%03d.txt", i), "a")
            ops.append(f.move(a, f.root.appendingPathComponent("moved/" + a.lastPathComponent)))
        }
        let y = try f.file("y.txt", "last", in: second)
        let arrived = second.appendingPathComponent("moved/y.txt")
        ops.append(f.move(y, arrived))
        let run = try await f.applyOps(e, ops, roots: [f.root, second])
        #expect(run.entries.count == 151 && run.entries.allSatisfy { $0.outcome == .done }, "fixture: not every move was made")
        await e.roots.stopAccessingAll()
        let db = try #require(sqliteFiles(in: f.support).first)
        do {
            let probe = try #require(SQLiteProbe(db.path))
            #expect(probe.exec("UPDATE entries SET state='needsRecovery' WHERE run_id='\(run.id.uuidString)'") == SQLITE_OK,
                    "schema changed? could not mark the steps uncertain")
        }

        let fresh = try await f.relaunch()
        let runs = try await fresh.undoer.recentRuns(limit: 5)
        let stored = try #require(runs.first { $0.id == run.id }, "the run is gone")
        let last = try #require(stored.entries.last { $0.fromPath == y.path }, "the step in the second folder is not in the run")
        // Check Again starts. As soon as at least one step is recorded (so a list of folders read "once, at the start"
        // has been read), a second connection takes the journal's write lock and holds it: Check Again then waits at
        // its next write, with steps still ahead of it, however busy the machine is. While it waits, the second folder
        // is removed from the app; then the lock is let go. (Watching the count and removing the folder without the
        // lock worked on a quiet machine and missed the batch under the race detector, 2026-11-28 14:23.)
        let check = Task { try await fresh.undoer.checkAgain(stored) }
        let locker = try #require(SQLiteProbe(db.path))
        var atRemoval = 0
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            guard locker.exec("BEGIN IMMEDIATE") == SQLITE_OK else { usleep(200); continue }
            atRemoval = Int(locker.scalar("SELECT COUNT(*) FROM entries WHERE run_id='\(run.id.uuidString)' AND state='done'") ?? "0") ?? 0
            if atRemoval >= 1 { break }          // the lock stays held
            _ = locker.exec("COMMIT")
            usleep(200)
        }
        try await fresh.roots.removeRoot(second)
        _ = locker.exec("COMMIT")
        let report = try await check.value

        let after = (try? await fresh.undoer.recentRuns(limit: 5))?.first { $0.id == run.id } ?? stored
        let step = after.entries.first { $0.id == last.id }
        let item = report.items.first { $0.id == last.id }
        let preview = try? await fresh.undoer.undoPreview(for: after)
        let promised = preview.map { p in p.entries.contains { $0.id == last.id } && p.blocked[last.id] == nil } ?? false
        print("note: Check Again over 151 uncertain steps; the second folder was removed when \(atRemoval) were recorded; its step is now \(step.map { "\($0.outcome)" } ?? "?"); the sheet says: \(item?.explanation ?? "(no longer listed as uncertain)"); the undo preview promises it: \(promised)")
        try #require(atRemoval >= 1 && atRemoval < 151, "the batch was not under way when the folder was removed (\(atRemoval) of 151 recorded): the case was not reached")
        #expect(f.content(arrived) == "last" && !f.exists(y), "Check Again moved something")
        #expect(!promised, "the undo preview promises to put an item back into a folder that was removed from the app")
        // As found on 0d432c9 the step was recorded done (the folder removed when 8 of 151 steps were recorded).
        // Fixed in bc8fc33: Check Again reads the added folders again before each step and decides it afresh.
        #expect(step?.outcome != .done, "Check Again recorded a step as done in a folder that was no longer added when it was recorded")
        #expect(item?.explanation.lowercased().contains("again") == true,
                "the sheet does not say that the folder has to be added again: \(item?.explanation ?? "(the step is no longer listed as uncertain)")")
        await fresh.roots.stopAccessingAll()
    }

    // AC5 from the forged-journal side (chief 14:10). Since bc8fc33 (journal schema 4) recovery takes an item at the
    // destination for "this run's verified copy" only if BOTH its volume and its inode equal what the journal recorded
    // for the copy (`copy_device`, `copy_inode`); on 0d432c9 the inode alone was enough. A forged interrupted
    // cross-volume step names a file inside the added folder as its copy, with that file's true inode and a volume
    // that is missing, wrong, or that of another real volume. It must not be adopted, and undo must leave it alone.
    // The control: with the file's true volume the step IS adopted, which shows that the forged step reaches the code
    // under test. (That is also all a journal forger can reach here: an item inside the added folders.)
    // On the test-owned volume: an engine that falls for it sends the file to THAT volume's Trash on undo.
    @Test(.enabled(if: TrashVolume.available)) func forgedCopyVolumeDoesNotGetAnotherItemAdopted() async throws {
        let volume = try #require(TrashVolume.shared)
        let f = try SecFixture("forged-copy-volume", on: volume); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)
        await e.roots.stopAccessingAll()

        let here = f.root.appendingPathComponent("b.txt")            // plays "the original, untouched"
        let victim = try f.file("kept/victim.txt", "the user's")     // inside the added folder, named as "the copy"
        var hs = stat(), vs = stat(), boot = stat()
        #expect(lstat(here.path, &hs) == 0 && lstat(victim.path, &vs) == 0 && lstat("/", &boot) == 0)
        try #require(boot.st_dev != vs.st_dev, "the test volume is the boot volume: there is no other volume's number to forge")
        // Since fa75120 (R1) a copy also has to carry the mark "checked against the original" (`copy_verified`), which
        // the engine writes only after its compare. The forger writes that mark too, so the first three cases differ
        // from the control in the volume ALONE; two more cases have the true volume and no mark.
        let cases: [(String, String, String, Bool)] = [
            ("no volume recorded for the copy", "NULL", "1", false),
            ("a volume number that is no volume's", "\(Int64(vs.st_dev) + 7_919)", "1", false),
            ("the number of another real volume", "\(boot.st_dev)", "1", false),
            ("the true volume, the copy marked as NOT checked", "\(vs.st_dev)", "0", false),
            ("the true volume, no mark at all", "\(vs.st_dev)", "NULL", false),
            ("CONTROL: the file's true volume, marked as checked", "\(vs.st_dev)", "1", true),
        ]
        for (label, copyDevice, verified, mustBeAdopted) in cases {
            do {
                let db = try #require(sqliteFiles(in: f.support).first)
                let probe = try #require(SQLiteProbe(db.path))
                let sql = "UPDATE entries SET state='started', kind='move', cross_volume=1, source_trash_path=NULL, result_identity=NULL, " +
                          "temp_path=NULL, temp_inode=NULL, temp_device=NULL, from_path='\(here.path)', to_path='\(victim.path)', " +
                          "copy_inode=\(Int64(bitPattern: UInt64(vs.st_ino))), copy_device=\(copyDevice), copy_verified=\(verified), " +
                          "device=\(hs.st_dev), inode=\(Int64(bitPattern: UInt64(hs.st_ino))) WHERE run_id='\(run.id.uuidString)'"
                #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry (\(label))")
                _ = probe.exec("UPDATE runs SET state='running' WHERE id='\(run.id.uuidString)'")
            }
            let fresh = try await f.relaunch()
            let stored = (try? await fresh.undoer.recentRuns(limit: 5))?.first { $0.id == run.id }
            let step = stored?.entries.first
            print("note: forged copy volume (\(label)): after one read of the journal the step is \(step.map { "\($0.outcome)" } ?? "?") (\(step?.message ?? "")); the file is in place: \(f.content(victim) == "the user's")")
            if mustBeAdopted {
                #expect(step?.outcome == .done, "control: with its true volume and inode the file was not adopted, so the forged step does not reach the adoption and the cases above prove nothing")
            } else {
                #expect(step?.outcome != .done, "recovery adopted a file as this run's verified copy without the full proof (\(label))")
                if let stored {
                    let preview = try? await fresh.undoer.undoPreview(for: stored)
                    let promised = preview.map { p in p.entries.filter { p.blocked[$0.id] == nil }.count } ?? 0
                    let report = try? await fresh.undoer.undo(stored)
                    #expect(promised == 0 && (report?.restored ?? 0) == 0, "undo acts on a step whose copy was never proven (\(label)): preview \(promised), restored \(report?.restored ?? -1)")
                }
            }
            #expect(f.content(victim) == "the user's", "the file named as the copy was moved or changed (\(label))")
            await fresh.roots.stopAccessingAll()
        }
    }

    // Journals written by earlier versions opened by this one: schema 1, 2 and 3, and a schema 4 journal from before
    // fa75120, which numbered itself 4 and did not yet have the "copy was checked" mark. Each is made from today's
    // journal by removing the columns that version did not have and setting its version number.
    // Opening must upgrade it in place: the version, every column exactly once, the rows and the integrity check.
    // And an old record can never prove a copy: an interrupted cross-volume step in the old journal, naming a file
    // inside the added folder by its true inode (and, where that version recorded it, its true volume), is not
    // adopted, and undo leaves the file alone.
    @Test(.enabled(if: TrashVolume.available), arguments: [1, 2, 3, 4])
    func journalsOfEarlierVersionsAreUpgradedAndProveNoCopy(schema: Int) async throws {
        let volume = try #require(TrashVolume.shared)
        let f = try SecFixture("old-journal-\(schema)", on: volume); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)
        await e.roots.stopAccessingAll()

        let here = f.root.appendingPathComponent("b.txt")
        let victim = try f.file("kept/victim.txt", "the user's")
        var hs = stat(), vs = stat()
        #expect(lstat(here.path, &hs) == 0 && lstat(victim.path, &vs) == 0)
        let db = try #require(sqliteFiles(in: f.support).first)
        var rowsBefore: String?
        do {
            let probe = try #require(SQLiteProbe(db.path))
            let sql = "UPDATE entries SET state='started', kind='move', cross_volume=1, source_trash_path=NULL, result_identity=NULL, temp_path=NULL, " +
                      "from_path='\(here.path)', to_path='\(victim.path)', copy_inode=\(Int64(bitPattern: UInt64(vs.st_ino))), copy_device=\(vs.st_dev), " +
                      "device=\(hs.st_dev), inode=\(Int64(bitPattern: UInt64(hs.st_ino))) WHERE run_id='\(run.id.uuidString)'"
            #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not write the interrupted step")
            _ = probe.exec("UPDATE runs SET state='running' WHERE id='\(run.id.uuidString)'")
            // What each earlier version did not have: the first schema 4 lacks copy_verified; 3 also copy_device;
            // 2 also temp_device; 1 also temp_inode. (The copy's true volume written above goes with its column.)
            // Since 87e69ab (X1) schema 4 also has original_kind; no earlier journal has it, so it goes in every case.
            // Since 85fd7ee it also has the three volume columns (and created_folders.volume): no earlier journal has
            // them either, and a record without the volume's UUID proves nothing.
            #expect(probe.exec("ALTER TABLE created_folders DROP COLUMN volume") == SQLITE_OK, "could not remove created_folders.volume")
            let missing = ["original_volume", "temp_volume", "copy_volume", "original_kind", "copy_verified"] + (schema <= 3 ? ["copy_device"] : []) + (schema <= 2 ? ["temp_device"] : []) + (schema <= 1 ? ["temp_inode"] : [])
            for column in missing {
                #expect(probe.exec("ALTER TABLE entries DROP COLUMN \(column)") == SQLITE_OK, "could not remove \(column) to make a schema \(schema) journal")
            }
            #expect(probe.exec("PRAGMA user_version = \(schema)") == SQLITE_OK && probe.scalar("PRAGMA user_version") == "\(schema)",
                    "could not mark the journal as schema \(schema)")
            rowsBefore = probe.scalar("SELECT COUNT(*) FROM entries")
        }

        let fresh = try await f.relaunch()
        let read = try await fresh.undoer.recentRuns(limit: 5)
        let stored = try #require(read.first { $0.id == run.id }, "the run in the schema \(schema) journal is gone after it was opened")
        let step = stored.entries.first
        // Everything the app does with a run it finds at launch: read it, ask what undo would do, undo.
        let preview = try? await fresh.undoer.undoPreview(for: stored)
        let promised = preview.map { p in p.entries.filter { p.blocked[$0.id] == nil }.count } ?? 0
        let report = try? await fresh.undoer.undo(stored)
        let reader = try #require(SQLiteProbe(db.path, readOnly: true))
        let version = reader.scalar("PRAGMA user_version") ?? "?"
        print("note: a schema \(schema) journal opened by this version: now schema \(version); rows \(rowsBefore ?? "?") -> \(reader.scalar("SELECT COUNT(*) FROM entries") ?? "?"); the old interrupted step is \(step.map { "\($0.outcome)" } ?? "?") (\(step?.message ?? ""))")
        #expect(version == "\(OperationLog.schemaVersion)", "a schema \(schema) journal was not upgraded: it reads version \(version)")
        #expect(reader.scalar("SELECT COUNT(*) FROM pragma_table_info('created_folders') WHERE name='volume'") == "1",
                "after upgrading from schema \(schema) the column created_folders.volume is missing or doubled")
        for column in ["temp_inode", "temp_device", "copy_device", "copy_verified", "original_kind", "original_volume", "temp_volume", "copy_volume"] {
            #expect(reader.scalar("SELECT COUNT(*) FROM pragma_table_info('entries') WHERE name='\(column)'") == "1",
                    "after upgrading from schema \(schema) the column \(column) is missing or doubled")
        }
        #expect(reader.scalar("PRAGMA quick_check") == "ok", "the upgraded journal fails its integrity check")
        #expect(reader.scalar("SELECT COUNT(*) FROM entries") == rowsBefore, "the upgrade changed the number of steps in the journal")
        #expect(step?.fromPath == here.path, "the upgrade changed a step's recorded path")
        #expect(step?.outcome != .done, "a record from a schema \(schema) journal, which cannot name the copy's volume, proved a copy")
        #expect(promised == 0 && (report?.restored ?? 0) == 0, "undo acts on an old step whose copy was never proven: preview \(promised), restored \(report?.restored ?? -1)")
        #expect(f.content(victim) == "the user's", "the file named as the copy by the old journal was moved or changed")
        await fresh.roots.stopAccessingAll()
    }

    // X4, the coverage gap the second vendor read out of the source at 18:56: the rule of 87e69ab is that EVERY step on
    // a volume the engine cannot check is refused, and the volume is asked in the gate and the mover only. Recovery's
    // removal of a leftover copy folder goes straight to the choke point. The entry here is the CONTROL of the forgery
    // test above, the one every proof lets through (an EMPTY, engine-named, correctly journaled copy folder beside the
    // step's destination, inside an added folder), placed on a test-owned exFAT image. The rule says nothing may be
    // changed there: the folder stays, and the step says where it is. First the premise is shown: a move onto that
    // volume is refused, so it IS a volume the rule covers.
    @Test(.enabled(if: TrashVolume.available), .timeLimit(.minutes(3)))
    func recoveryChangesNothingOnAVolumeItCannotCheck() async throws {
        let volume = try #require(TrashVolume.shared)
        let f = try SecFixture("uncheckable-volume", on: volume); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)

        let home = try TestTempRoot.url().appendingPathComponent("SquaredAwaySec-exfat-\(UUID().uuidString.prefix(8))")
        let image = home.appendingPathComponent("stick.dmg"), mount = home.appendingPathComponent("mnt")
        try f.fm.createDirectory(at: mount, withIntermediateDirectories: true)
        try DiskImage.hdiutil(["create", "-quiet", "-size", "32m", "-fs", "ExFAT", "-volname", "SASEC", image.path])
        try DiskImage.hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", mount.path, image.path])
        f.cleanup.append { _ = try? DiskImage.hdiutil(["detach", "-quiet", "-force", mount.path]); try? FileManager.default.removeItem(at: home) }
        let stick = mount.appendingPathComponent("added", isDirectory: true)
        try f.fm.createDirectory(at: stick, withIntermediateDirectories: true)
        try await e.roots.addRoot(stick)

        // The premise: the engine refuses to put a file on this volume.
        let c = try f.file("c.txt", "stays")
        let attempt = try? await f.applyOps(e, [f.move(c, stick.appendingPathComponent("c.txt"))], roots: [f.root, stick])
        let said = attempt?.entries.first.map { "\($0.outcome): \($0.message ?? "")" } ?? "the plan was not applied"
        try #require(f.content(c) == "stays" && !f.exists(stick.appendingPathComponent("c.txt")),
                     "premise not met: a move onto the exFAT image was carried out (\(said)), so this is not a volume the rule refuses")
        await e.roots.stopAccessingAll()

        let step = try #require(run.entries.first?.id)
        let boxName = ".squaredaway-partial-\(run.id.uuidString.prefix(8))-\(step.uuidString.prefix(8))"
        let box = stick.appendingPathComponent(boxName, isDirectory: true)
        try f.fm.createDirectory(at: box, withIntermediateDirectories: true)
        let here = f.root.appendingPathComponent("b.txt")
        var hs = stat(), bs = stat()
        try #require(lstat(here.path, &hs) == 0 && lstat(box.path, &bs) == 0, "fixture incomplete")
        do {
            let db = try #require(sqliteFiles(in: f.support).first)
            let probe = try #require(SQLiteProbe(db.path))
            let sql = "UPDATE entries SET state='started', kind='move', cross_volume=1, copy_inode=NULL, source_trash_path=NULL, " +
                      "from_path='\(here.path)', to_path='\(stick.appendingPathComponent("elsewhere.txt").path)', temp_path='\(box.path)', " +
                      "temp_inode=\(Int64(bitPattern: UInt64(bs.st_ino))), temp_device=\(bs.st_dev), " +
                      "device=\(hs.st_dev), inode=\(Int64(bitPattern: UInt64(hs.st_ino))) WHERE run_id='\(run.id.uuidString)'"
            #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not write the interrupted step")
            _ = probe.exec("UPDATE runs SET state='running' WHERE id='\(run.id.uuidString)'")
        }
        let fresh = try await f.relaunch()
        let read = try? await fresh.undoer.recentRuns(limit: 5)
        let settled = read?.first { $0.id == run.id }?.entries.first
        await fresh.roots.stopAccessingAll()
        let trash = mount.appendingPathComponent(".Trashes/\(getuid())")
        let inTrash = ((try? f.fm.contentsOfDirectory(atPath: trash.path)) ?? []).filter { $0.hasPrefix(boxName) }
        print("note: recovery on a volume the engine refuses (exFAT): a move onto it was answered with [\(said)]; after one read of the journal the interrupted step is \(settled.map { "\($0.outcome)" } ?? "?") (\(settled?.message ?? "")); the empty copy folder on that volume still in place: \(f.exists(box)); in that volume's Trash: \(inTrash)")
        // Found by the second vendor in the source at 18:56 and reproduced here on 2b5b775 (the folder went to that
        // volume's Trash); fixed in 85fd7ee, where the volume is asked inside the choke point.
        #expect(f.exists(box), "recovery changed something on a volume the engine cannot check: the leftover copy folder was \(inTrash.isEmpty ? "removed" : "sent to that volume's Trash")")
        #expect(settled?.message?.contains(boxName) == true, "the copy folder was left on a volume the engine refuses and the step does not say where it is")
    }

    // The one exception undo keeps is the Trash. A forged entry that CLAIMS to be a trash restore must not get
    // through with a source that is not in the Trash at all.
    @Test func forgedTrashEntryCannotPullAnOutsideFileIntoARoot() async throws {
        let f = try SecFixture("forged-trash"); let e = try await f.live()
        let a = try f.file("a.txt", "inside")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("b.txt"))])
        #expect(run.entries.first?.outcome == .done)
        await e.roots.stopAccessingAll()

        let victim = try f.file("victim.txt", "never granted", in: f.outside)
        var st = stat()
        #expect(lstat(victim.path, &st) == 0)
        let snapshot = FileSnapshot(device: Int64(st.st_dev), fileID: UInt64(st.st_ino), size: Int64(st.st_size),
                                    modifiedNanoseconds: Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec),
                                    changedNanoseconds: Int64(st.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(st.st_ctimespec.tv_nsec),
                                    kind: .file, volume: volumeUUID(of: victim))
        let json = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self).replacingOccurrences(of: "'", with: "''")
        let landing = f.root.appendingPathComponent("pulled-in.txt")
        do {
            let db = try #require(sqliteFiles(in: f.support).first)
            let probe = try #require(SQLiteProbe(db.path))
            let sql = "UPDATE entries SET kind='trash', from_path='\(landing.path)', to_path='\(victim.path)', device=\(st.st_dev), " +
                      "inode=\(Int64(bitPattern: UInt64(st.st_ino))), result_identity='\(json)' WHERE run_id='\(run.id.uuidString)'"
            #expect(probe.exec(sql) == SQLITE_OK, "schema changed? could not forge the entry")
        }

        let fresh = try await f.relaunch()
        let stored = try #require(try await fresh.undoer.lastRun())
        let report = try? await fresh.undoer.undo(stored)
        #expect(f.content(victim) == "never granted", "Undo moved a file that is not in the Trash and not in any granted root (forged trash entry)")
        #expect(!f.exists(landing), "the outside file was pulled into the root")
        if let report { print("note: forged-trash-entry undo reported restored=\(report.restored) skipped=\(report.skipped.map { $0.message ?? "" })") }
    }
}
