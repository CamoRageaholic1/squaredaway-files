import Foundation

/// The durable record behind apply and undo (invariant 7). A run and every intended step are written
/// before the first change; each step is marked started (with the item's identity and any temporary
/// location) before it touches the disk and finished right after. Paths plus the minimum identity and
/// recovery metadata, never file contents (invariant 9). SQLite in WAL mode with synchronous=FULL: a
/// commit is durable when the call returns. Folder 0700, database 0600, every value bound.
actor OperationLog {
    static let schemaVersion = 1

    enum State: String { case pending, started, done, skipped, failed, undone, needsRecovery }

    struct Entry: Sendable {
        var id: UUID
        var position: Int
        var kind: String
        var fromPath: String
        var toPath: String?
        var tag: String?
        var state: State
        var message: String?
        /// Identity of the item when its step started (the original, for every kind).
        var device: Int64?
        var inode: UInt64?
        /// What the step left behind: the moved item, the verified copy, the trashed item, the tagged item.
        var resultIdentity: FileSnapshot?
        var tempPath: String?
        var copyInode: UInt64?
        var sourceTrashPath: String?
        var crossVolume: Bool
        var tagWasPresent: Bool?

        var original: FileIdentity? {
            guard let device, let inode else { return nil }
            return FileIdentity(device: device, inode: inode, isDirectory: false, isSymlink: false)
        }

        var publicEntry: OperationEntry {
            let outcome: OperationEntry.Outcome
            switch state {
            case .done: outcome = .done
            case .undone: outcome = .undone
            case .failed: outcome = .failed
            case .skipped: outcome = .skipped
            case .pending, .started: outcome = .pending
            case .needsRecovery: outcome = .needsRecovery
            }
            return OperationEntry(id: id, kind: kind, fromPath: fromPath, toPath: toPath, tag: tag, outcome: outcome,
                                  message: message, resultIdentity: resultIdentity, sourceTrashPath: sourceTrashPath,
                                  tagWasPresent: tagWasPresent)
        }
    }

    struct Run: Sendable {
        var id: UUID
        var date: Date
        var ruleSetName: String
        var isFinished: Bool
        var completion: RunCompletion
        var isUndone: Bool
        var entries: [Entry]

        var publicRun: OperationRun {
            OperationRun(id: id, date: date, ruleSetName: ruleSetName, entries: entries.map(\.publicEntry),
                         isUndone: isUndone, completion: completion)
        }
    }

    struct CreatedFolder: Sendable { var path: String; var device: Int64; var inode: UInt64 }

    /// Identifies this process, so a run left "running" by a process that died can be told apart from
    /// one this process is applying right now.
    static let processToken = UUID().uuidString
    private static let activeLock = NSLock()
    nonisolated(unsafe) private static var activeRuns = Set<UUID>()

    static func setActive(_ id: UUID, _ active: Bool) {
        activeLock.lock(); defer { activeLock.unlock() }
        if active { activeRuns.insert(id) } else { activeRuns.remove(id) }
    }

    private static func isActive(_ id: UUID) -> Bool {
        activeLock.lock(); defer { activeLock.unlock() }
        return activeRuns.contains(id)
    }

    nonisolated let folder: URL
    private var db: SQLiteDatabase?

    /// The journal lives in its own folder inside the support directory.
    init(supportDirectory: URL) { folder = supportDirectory.appendingPathComponent("Journal", isDirectory: true) }

    private func database() throws -> SQLiteDatabase {
        if let db { return db }
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard chmod(folder.path, 0o700) == 0 else { throw FileOps.Failure("cannot protect \(folder.path)") }
            let path = folder.appendingPathComponent("operations.sqlite").path
            // Create the file 0600 before SQLite does; its -wal and -shm files inherit the mode.
            let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { throw FileOps.Failure("cannot open \(path): \(FileOps.errnoText())") }
            fchmod(fd, 0o600)
            close(fd)
            let db = try SQLiteDatabase(path: path)
            try db.execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL; PRAGMA foreign_keys=ON;")
            let version = Int(try db.rows("PRAGMA user_version").first?.first?.int ?? 0)
            guard version <= Self.schemaVersion else {
                throw FileOps.Failure("the operation log was written by a newer version of Arbor (schema \(version))")
            }
            if version == 0 {
                try db.transaction {
                    try db.execute("""
                        CREATE TABLE runs (
                          seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, date REAL NOT NULL,
                          rule_set_name TEXT NOT NULL, state TEXT NOT NULL, completion TEXT NOT NULL,
                          owner_pid INTEGER NOT NULL, owner_token TEXT NOT NULL, is_undone INTEGER NOT NULL DEFAULT 0);
                        CREATE TABLE entries (
                          id TEXT PRIMARY KEY, run_id TEXT NOT NULL REFERENCES runs(id), position INTEGER NOT NULL,
                          kind TEXT NOT NULL, from_path TEXT NOT NULL, to_path TEXT, tag TEXT, state TEXT NOT NULL,
                          message TEXT, device INTEGER, inode INTEGER, result_identity TEXT, temp_path TEXT,
                          copy_inode INTEGER, source_trash_path TEXT, cross_volume INTEGER NOT NULL DEFAULT 0,
                          tag_was_present INTEGER);
                        CREATE INDEX entries_by_run ON entries(run_id, position);
                        CREATE TABLE created_folders (
                          run_id TEXT NOT NULL REFERENCES runs(id), position INTEGER NOT NULL, path TEXT NOT NULL,
                          device INTEGER NOT NULL, inode INTEGER NOT NULL);
                        PRAGMA user_version=\(Self.schemaVersion);
                        """)
                }
            }
            self.db = db
            return db
        } catch let e as ArborError {
            throw e
        } catch {
            throw ArborError.operationLog(reason: error.localizedDescription)
        }
    }

    private func write(_ body: (SQLiteDatabase) throws -> Void) throws {
        let db = try database()
        do { try db.transaction { try body(db) } }
        catch { throw ArborError.operationLog(reason: error.localizedDescription) }
    }

    // MARK: apply

    func beginRun(id: UUID, date: Date, ruleSetName: String, entries: [Entry]) throws {
        try write { db in
            try db.run("""
                INSERT INTO runs (id, date, rule_set_name, state, completion, owner_pid, owner_token)
                VALUES (?, ?, ?, 'running', ?, ?, ?)
                """, [.text(id.uuidString), .double(date.timeIntervalSince1970), .text(ruleSetName),
                      .text(RunCompletion.completed.rawValue), .int(Int64(getpid())), .text(Self.processToken)])
            for e in entries {
                try db.run("""
                    INSERT INTO entries (id, run_id, position, kind, from_path, to_path, tag, state, message)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, [.text(e.id.uuidString), .text(id.uuidString), .int(Int64(e.position)), .text(e.kind),
                          .text(e.fromPath), .init(e.toPath), .init(e.tag), .text(e.state.rawValue), .init(e.message)])
            }
        }
    }

    /// Recorded before the step touches the disk.
    func markStarted(_ id: UUID, original: FileIdentity, tempPath: String? = nil, crossVolume: Bool = false,
                     tagWasPresent: Bool? = nil) throws {
        try write { db in
            try db.run("""
                UPDATE entries SET state='started', device=?, inode=?, temp_path=?, cross_volume=?, tag_was_present=?
                WHERE id=?
                """, [.int(original.device), .init(original.inode), .init(tempPath), .int(crossVolume ? 1 : 0),
                      tagWasPresent.map { .int($0 ? 1 : 0) } ?? .null, .text(id.uuidString)])
        }
    }

    func recordTemp(_ id: UUID, path: String) throws {
        try write { db in try db.run("UPDATE entries SET temp_path=? WHERE id=?", [.text(path), .text(id.uuidString)]) }
    }

    func recordCopy(_ id: UUID, copyInode: UInt64) throws {
        try write { db in try db.run("UPDATE entries SET copy_inode=? WHERE id=?", [.init(copyInode), .text(id.uuidString)]) }
    }

    func recordSourceTrash(_ id: UUID, path: String) throws {
        try write { db in try db.run("UPDATE entries SET source_trash_path=? WHERE id=?", [.text(path), .text(id.uuidString)]) }
    }

    func finish(_ id: UUID, _ state: State, toPath: String? = nil, message: String? = nil,
                result: FileSnapshot? = nil, tagWasPresent: Bool? = nil) throws {
        try write { db in
            try db.run("""
                UPDATE entries SET state=?, to_path=COALESCE(?, to_path), message=?,
                  result_identity=COALESCE(?, result_identity), tag_was_present=COALESCE(?, tag_was_present)
                WHERE id=?
                """, [.text(state.rawValue), .init(toPath), .init(message), .init(result.flatMap(Self.encode)),
                      tagWasPresent.map { .int($0 ? 1 : 0) } ?? .null, .text(id.uuidString)])
        }
    }

    func recordCreatedFolder(run: UUID, path: String, identity: FileIdentity) throws {
        try write { db in
            let n = try db.rows("SELECT COUNT(*) FROM created_folders WHERE run_id=?", [.text(run.uuidString)]).first?.first?.int ?? 0
            try db.run("INSERT INTO created_folders (run_id, position, path, device, inode) VALUES (?, ?, ?, ?, ?)",
                       [.text(run.uuidString), .int(n), .text(path), .int(identity.device), .init(identity.inode)])
        }
    }

    func finishRun(_ id: UUID, completion: RunCompletion) throws {
        try write { db in
            try db.run("UPDATE runs SET state='finished', completion=? WHERE id=?", [.text(completion.rawValue), .text(id.uuidString)])
        }
    }

    // MARK: undo

    func markUndone(_ id: UUID) throws {
        try write { db in try db.run("UPDATE entries SET state='undone' WHERE id=? AND state='done'", [.text(id.uuidString)]) }
    }

    func markRunUndone(_ id: UUID) throws {
        try write { db in try db.run("UPDATE runs SET is_undone=1 WHERE id=?", [.text(id.uuidString)]) }
    }

    func createdFolders(run: UUID) throws -> [CreatedFolder] {
        try database().rows("SELECT path, device, inode FROM created_folders WHERE run_id=? ORDER BY position",
                            [.text(run.uuidString)]).compactMap { row in
            guard let path = row[0].text, let device = row[1].int, let inode = row[2].int else { return nil }
            return CreatedFolder(path: path, device: device, inode: UInt64(bitPattern: inode))
        }
    }

    // MARK: reading

    func run(id: UUID) throws -> Run? {
        try reconcileInterruptedRuns()
        return try loadRun(id: id)
    }

    func recentRuns(limit: Int) throws -> [Run] {
        try reconcileInterruptedRuns()
        let ids = try database().rows("SELECT id FROM runs ORDER BY seq DESC LIMIT ?", [.int(Int64(max(0, limit)))])
        return try ids.compactMap { $0[0].text.flatMap(UUID.init(uuidString:)) }.compactMap { try loadRun(id: $0) }
    }

    private func loadRun(id: UUID) throws -> Run? {
        let db = try database()
        guard let row = try db.rows("SELECT date, rule_set_name, state, completion, is_undone FROM runs WHERE id=?",
                                    [.text(id.uuidString)]).first else { return nil }
        let entries = try db.rows("""
            SELECT id, position, kind, from_path, to_path, tag, state, message, device, inode, result_identity,
                   temp_path, copy_inode, source_trash_path, cross_volume, tag_was_present
            FROM entries WHERE run_id=? ORDER BY position
            """, [.text(id.uuidString)]).map { r -> Entry in
            // An unreadable record must never look like something undo may act on.
            let state = r[6].text.flatMap(State.init(rawValue:)) ?? .needsRecovery
            return Entry(id: r[0].text.flatMap(UUID.init(uuidString:)) ?? UUID(), position: Int(r[1].int ?? 0),
                         kind: r[2].text ?? "?", fromPath: r[3].text ?? "", toPath: r[4].text, tag: r[5].text,
                         state: state, message: r[7].text, device: r[8].int, inode: r[9].int.map { UInt64(bitPattern: $0) },
                         resultIdentity: r[10].text.flatMap(Self.decode), tempPath: r[11].text,
                         copyInode: r[12].int.map { UInt64(bitPattern: $0) }, sourceTrashPath: r[13].text,
                         crossVolume: (r[14].int ?? 0) != 0, tagWasPresent: r[15].int.map { $0 != 0 })
        }
        let finished = row[2].text == "finished"
        return Run(id: id, date: Date(timeIntervalSince1970: row[0].double ?? 0), ruleSetName: row[1].text ?? "",
                   isFinished: finished,
                   completion: finished ? (row[3].text.flatMap(RunCompletion.init(rawValue:)) ?? .needsRecovery) : .completed,
                   isUndone: (row[4].int ?? 0) != 0, entries: entries)
    }

    private static func encode(_ s: FileSnapshot) -> String? {
        (try? JSONEncoder().encode(s)).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func decode(_ text: String) -> FileSnapshot? {
        try? JSONDecoder().decode(FileSnapshot.self, from: Data(text.utf8))
    }

    // MARK: recovery

    /// A run still marked running whose process is gone was interrupted (crash, kill, power loss). Each
    /// started step is settled by looking at the disk, pending steps become skipped, and the run is closed
    /// as cancelled, or needsRecovery when a step's state cannot be proven, so undo sees what happened.
    private func reconcileInterruptedRuns() throws {
        let db = try database()
        let running = try db.rows("SELECT id, owner_pid, owner_token FROM runs WHERE state='running'")
        for row in running {
            guard let id = row[0].text.flatMap(UUID.init(uuidString:)) else { continue }
            let pid = Int32(row[1].int ?? 0), token = row[2].text ?? ""
            if token == Self.processToken {
                if Self.isActive(id) { continue }
            } else if kill(pid, 0) == 0 || errno == EPERM {
                continue   // another live process (a second app instance) still owns it
            }
            guard let run = try loadRun(id: id) else { continue }
            var unproven = false
            for entry in run.entries where entry.state == .pending || entry.state == .started {
                let settled = entry.state == .pending
                    ? Recovery.Settled(state: .skipped, message: "Not run: Arbor stopped before this step.")
                    : Recovery.settle(entry)
                if settled.state == .needsRecovery { unproven = true }
                if let trash = settled.sourceTrashPath { try recordSourceTrash(entry.id, path: trash) }
                try finish(entry.id, settled.state, toPath: settled.toPath, message: settled.message, result: settled.result)
            }
            try finishRun(id, completion: unproven ? .needsRecovery : .cancelled)
        }
    }
}
