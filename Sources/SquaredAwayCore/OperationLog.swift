import Foundation
import SQLite3

/// The durable record behind apply and undo (invariant 7). A run and every intended step are written
/// before the first change; each step is marked started (with the item's identity and any temporary
/// location) before it touches the disk and finished right after. Paths plus the minimum identity and
/// recovery metadata, never file contents (invariant 9). SQLite in WAL mode with synchronous=FULL: a
/// commit is durable when the call returns. Folder 0700, database 0600, every value bound.
actor OperationLog {
    static let schemaVersion = 4

    /// SEC-045 retention (chief's policy, the owner may override): every run from the last 90 days and at
    /// least the newest 200 are kept; a run that is unfinished or holds an uncertain step is never pruned.
    /// A pruned run is no longer undoable; `undo` then reports runNotFound.
    static let retentionDays: Double = 90
    static let retentionMinimumRuns = 200
    /// Upper bound for the WAL file after a checkpoint.
    static let walSizeLimitBytes = 4 << 20

    enum State: String { case pending, started, done, skipped, failed, undone, undoing, needsRecovery }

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
        /// SEC-053: identity of the engine's own folder for a cross-volume copy, journaled before any byte is
        /// copied into it. Recovery may remove a leftover only when it is that folder.
        var tempInode: UInt64? = nil
        var tempDevice: Int64? = nil
        /// AC5: the volume of the cross-volume copy itself (copy_inode's volume). Its own column: temp_device is
        /// the copy FOLDER's, and undo rewrites the temp columns with its own folder.
        var copyDevice: Int64? = nil
        /// R1: set only once the copy was compared with the original (onCopied), never for the empty target.
        var copyVerified: Bool = false
        /// X1: what the original WAS when its step started: "file", "folder" or "link" (nil in a record written
        /// before schema 4 had it). Recovery picks the cleanup rule from it, and a record without one gets the strict
        /// rule; the choke point decides again from what the child is on its own descriptor.
        var originalKind: String? = nil
        /// AS-051/AS-052 (schema 4): the UUID of the volume of each journaled identity, read in the same observation
        /// as its inode: the original's, the copy folder's, the copy's. (The result's is inside result_identity, as
        /// FileSnapshot.volume.) A record without one, written by an older version or forged, builds no identity, so
        /// it proves nothing, and the step says so (`olderRecord`).
        var originalVolume: UUID? = nil
        var tempVolume: UUID? = nil
        var copyVolume: UUID? = nil

        /// The original as journaled, only together with its volume.
        var original: FileIdentity? {
            guard let device, let inode, let originalVolume else { return nil }
            return FileIdentity(device: device, inode: inode, isDirectory: originalKind == "folder", isSymlink: originalKind == "link",
                                volume: originalVolume)
        }

        /// The original's numbers were journaled, but not its volume: an older version wrote it (or it was forged).
        var originalLacksVolume: Bool { device != nil && inode != nil && originalVolume == nil }

        /// The engine's own copy folder as journaled (SEC-053), only together with its volume.
        var temp: FileIdentity? {
            guard let tempInode, let tempDevice, let tempVolume else { return nil }
            return FileIdentity(device: tempDevice, inode: tempInode, isDirectory: true, isSymlink: false, volume: tempVolume)
        }

        /// The cross-volume copy as journaled (AC5), only together with its volume. Its kind is the original's.
        var copy: FileIdentity? {
            guard let copyInode, let copyDevice, let copyVolume else { return nil }
            return FileIdentity(device: copyDevice, inode: copyInode, isDirectory: originalKind == "folder", isSymlink: originalKind == "link",
                                volume: copyVolume)
        }

        /// The sentence for a step whose record cannot prove which disk its items are on.
        static let olderRecord = "This step was recorded without the lasting identity of its disk (by an older version), so it cannot be proven and was left alone."

        static func kind(of identity: FileIdentity) -> String {
            identity.isSymlink ? "link" : identity.isDirectory ? "folder" : "file"
        }

        var publicEntry: OperationEntry {
            let outcome: OperationEntry.Outcome
            switch state {
            case .done: outcome = .done
            case .undone: outcome = .undone
            case .failed: outcome = .failed
            case .skipped: outcome = .skipped
            case .pending, .started, .undoing: outcome = .pending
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

    struct CreatedFolder: Sendable {
        var path: String; var device: Int64; var inode: UInt64
        /// AS-051/AS-052: the folder's volume; without it the folder is never taken as this run's.
        var volume: UUID? = nil
        var identity: FileIdentity? {
            guard let volume else { return nil }
            return FileIdentity(device: device, inode: inode, isDirectory: true, isSymlink: false, volume: volume)
        }
    }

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
    private var prunedThisProcess = false

    /// The journal lives in its own folder inside the support directory.
    init(supportDirectory: URL) { folder = supportDirectory.appendingPathComponent("Journal", isDirectory: true) }

    private func database(setAsideDamaged: Bool = true) throws -> SQLiteDatabase {
        if let db { return db }
        do {
            try Self.ensurePrivateFolder(folder.deletingLastPathComponent().path, mayAlreadyExist: true)
            try Self.ensurePrivateFolder(folder.path, mayAlreadyExist: true)
            // SQLITE_OPEN_NOFOLLOW refuses a link anywhere in the path (/var is one), so open the real location.
            let path = Paths.join(Paths.canonicalFolder(folder.path), "operations.sqlite")
            try Self.ensurePrivateFile(path)
            let db: SQLiteDatabase
            do {
                db = try SQLiteDatabase(path: path)
                try Self.configure(db)
            } catch let e as SQLiteDatabase.Failure where e.isDamaged {
                guard setAsideDamaged else { throw SquaredAwayError.operationLog(reason: "the operation log cannot be read (it was left as it is)") }
                throw SquaredAwayError.operationLog(reason: Self.setAside(path))
            }
            self.db = db
            return db
        } catch let e as SquaredAwayError {
            throw e
        } catch {
            throw SquaredAwayError.operationLog(reason: error.localizedDescription)
        }
    }

    /// SR-D3..D5: durable on power loss, refuses newer schemas, checks integrity before any use.
    private static func configure(_ db: SQLiteDatabase) throws {
        let mode = try db.rows("PRAGMA journal_mode=WAL").first?.first?.text   // squaredaway:sql-literal-ok
        guard mode?.lowercased() == "wal" else { throw FileOps.Failure("the log could not switch to WAL (got \(mode ?? "nothing"))") }
        // On macOS fsync does not flush the drive cache; without fullfsync a power cut can lose a "durable" intent.
        try db.execute("""
            PRAGMA synchronous=FULL; PRAGMA fullfsync=ON; PRAGMA checkpoint_fullfsync=ON;
            PRAGMA foreign_keys=ON; PRAGMA cell_size_check=ON; PRAGMA trusted_schema=OFF;
            PRAGMA journal_size_limit=\(walSizeLimitBytes);
            """)
        let check = try db.rows("PRAGMA quick_check").first?.first?.text   // squaredaway:sql-literal-ok
        guard check == "ok" else { throw SQLiteDatabase.Failure(message: "quick_check: \(check ?? "no answer")", code: SQLITE_CORRUPT) }
        // The version is read and checked inside the same transaction that creates or upgrades the schema, so a
        // second process cannot upgrade it in between (astra, 38bda54).
        try db.transaction {
            let version = Int(try db.rows("PRAGMA user_version").first?.first?.int ?? 0)   // squaredaway:sql-literal-ok
            guard version <= schemaVersion else {
                throw SquaredAwayError.operationLog(reason: "the operation log was written by a newer version of the app (schema \(version)); nothing will be changed until that version is used")
            }
            if version == 0 {
                try db.execute(schema)
            } else {
                // Schemas 2 to 4 each added columns to entries (SEC-053: the copy folder's inode and volume; AC5: the
                // copy's own volume; R1: its verified mark). Every column a journal lacks is added, and only those,
                // so an upgrade from any earlier schema, or a schema-4 journal opened before R1, lands the same.
                let have = try Self.entryColumns(db)
                let added: [(String, String)] = [
                    ("temp_inode", "ALTER TABLE entries ADD COLUMN temp_inode INTEGER;"),
                    ("temp_device", "ALTER TABLE entries ADD COLUMN temp_device INTEGER;"),
                    ("copy_device", "ALTER TABLE entries ADD COLUMN copy_device INTEGER;"),
                    ("copy_verified", "ALTER TABLE entries ADD COLUMN copy_verified INTEGER;"),
                    ("original_kind", "ALTER TABLE entries ADD COLUMN original_kind TEXT;"),
                    ("original_volume", "ALTER TABLE entries ADD COLUMN original_volume TEXT;"),
                    ("temp_volume", "ALTER TABLE entries ADD COLUMN temp_volume TEXT;"),
                    ("copy_volume", "ALTER TABLE entries ADD COLUMN copy_volume TEXT;"),
                ]
                for (column, statement) in added where !have.contains(column) { try db.execute(statement) }
                // AS-051/AS-052: the created folders' volume, the same way.
                if !(try Self.folderColumns(db)).contains("volume") { try db.execute("ALTER TABLE created_folders ADD COLUMN volume TEXT;") }
                if version < schemaVersion { try db.execute("PRAGMA user_version=4;") }
            }
        }
    }

    private static let schema = """
        CREATE TABLE runs (
          seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT NOT NULL UNIQUE, date REAL NOT NULL,
          rule_set_name TEXT NOT NULL, state TEXT NOT NULL, completion TEXT NOT NULL,
          owner_pid INTEGER NOT NULL, owner_token TEXT NOT NULL, is_undone INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE entries (
          id TEXT PRIMARY KEY, run_id TEXT NOT NULL REFERENCES runs(id), position INTEGER NOT NULL,
          kind TEXT NOT NULL, from_path TEXT NOT NULL, to_path TEXT, tag TEXT, state TEXT NOT NULL,
          message TEXT, device INTEGER, inode INTEGER, result_identity TEXT, temp_path TEXT,
          copy_inode INTEGER, source_trash_path TEXT, cross_volume INTEGER NOT NULL DEFAULT 0,
          tag_was_present INTEGER, temp_inode INTEGER, temp_device INTEGER, copy_device INTEGER, copy_verified INTEGER,
          original_kind TEXT, original_volume TEXT, temp_volume TEXT, copy_volume TEXT);
        CREATE INDEX entries_by_run ON entries(run_id, position);
        CREATE TABLE created_folders (
          run_id TEXT NOT NULL REFERENCES runs(id), position INTEGER NOT NULL, path TEXT NOT NULL,
          device INTEGER NOT NULL, inode INTEGER NOT NULL, volume TEXT);
        PRAGMA user_version=4;
        """

    /// SR-D1: a real folder (not a link) owned by this user and closed to everyone else.
    static func ensurePrivateFolder(_ path: String, mayAlreadyExist: Bool) throws {
        if mkdir(path, 0o700) == 0 { chmod(path, 0o700); return }
        guard errno == EEXIST, mayAlreadyExist else { throw FileOps.Failure("cannot create \(path): \(FileOps.errnoText())") }
        var st = stat()
        guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFDIR else { throw FileOps.Failure("\(path) is not a folder") }
        guard st.st_uid == getuid() else { throw FileOps.Failure("\(path) belongs to another user") }
        guard st.st_mode & 0o022 == 0 else { throw FileOps.Failure("\(path) can be written by other users") }
    }

    /// SR-D2: the database file is created 0600 before SQLite opens it; its -wal and -shm inherit that.
    private static func ensurePrivateFile(_ path: String) throws {
        var fd = open(path, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        if fd < 0, errno == EEXIST { fd = open(path, O_RDWR | O_NOFOLLOW | O_CLOEXEC) }
        guard fd >= 0 else { throw FileOps.Failure("cannot open \(path): \(FileOps.errnoText())") }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_uid == getuid() else {
            throw FileOps.Failure("\(path) is not a private regular file")
        }
        fchmod(fd, 0o600)
    }

    /// SR-D5: a damaged journal is moved aside, never deleted. Nothing changes on this call; the next one
    /// starts a fresh journal, and the message says where the old one went.
    private static func setAside(_ path: String) -> String {
        let stamp = Int(Date().timeIntervalSince1970)
        let aside = (path as NSString).deletingLastPathComponent + "/journal.corrupt-\(stamp).sqlite"
        let moved = renamex_np(path, aside, UInt32(RENAME_EXCL)) == 0
        for suffix in ["-wal", "-shm"] { _ = renamex_np(path + suffix, aside + suffix, UInt32(RENAME_EXCL)) }
        return moved
            ? "the operation log was damaged; it was kept as \(aside) and a new one starts with the next run. Nothing was changed."
            : "the operation log is damaged and could not be set aside. Nothing was changed."
    }

    private func write(_ body: (SQLiteDatabase) throws -> Void) throws {
        let db = try database()
        do { try db.transaction { try body(db) } }
        catch { throw SquaredAwayError.operationLog(reason: error.localizedDescription) }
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
                UPDATE entries SET state='started', device=?, inode=?, original_kind=?, original_volume=?, temp_path=?, cross_volume=?,
                  tag_was_present=?
                WHERE id=?
                """, [.int(original.device), .init(original.inode), .text(Entry.kind(of: original)), .init(original.volume?.uuidString),
                      .init(tempPath), .int(crossVolume ? 1 : 0), tagWasPresent.map { .int($0 ? 1 : 0) } ?? .null, .text(id.uuidString)])
        }
    }

    func recordTemp(_ id: UUID, path: String) throws {
        try write { db in try db.run("UPDATE entries SET temp_path=? WHERE id=?", [.text(path), .text(id.uuidString)]) }
    }

    /// `volume`: the copy folder's volume (AS-051/AS-052); a record without it never proves the folder is ours.
    func recordTempIdentity(_ id: UUID, device: Int64, inode: UInt64, volume: UUID? = nil) throws {
        try write { db in
            try db.run("UPDATE entries SET temp_device=?, temp_inode=?, temp_volume=? WHERE id=?",
                       [.int(device), .init(inode), .init(volume?.uuidString), .text(id.uuidString)])
        }
    }

    /// The same, from the identity the choke point returned (its volume included).
    func recordTempIdentity(_ id: UUID, _ folder: FileIdentity) throws {
        try recordTempIdentity(id, device: folder.device, inode: folder.inode, volume: folder.volume)
    }

    /// `device`: the copy's own volume (AC5); a record without it never proves a copy. `verified` (R1): false for
    /// the empty target made before the copy, true once the copy was compared with the original.
    /// `volume` (AS-051/AS-052): the copy's volume; a record without it never proves a copy either.
    func recordCopy(_ id: UUID, copyInode: UInt64, device: Int64? = nil, volume: UUID? = nil, verified: Bool = false) throws {
        try write { db in
            try db.run("UPDATE entries SET copy_inode=?, copy_device=?, copy_volume=?, copy_verified=? WHERE id=?",
                       [.init(copyInode), device.map { .int($0) } ?? .null, .init(volume?.uuidString), .int(verified ? 1 : 0), .text(id.uuidString)])
        }
    }

    /// The same, from the identity the choke point returned (its volume included).
    func recordCopy(_ id: UUID, _ copy: FileIdentity, verified: Bool) throws {
        try recordCopy(id, copyInode: copy.inode, device: copy.device, volume: copy.volume, verified: verified)
    }

    /// The columns the entries table has (a journal from before a column was added lacks it).
    static func entryColumns(_ db: SQLiteDatabase) throws -> Set<String> {
        Set(try db.rows("PRAGMA table_info(entries)").compactMap { $0.count > 1 ? $0[1].text : nil })   // squaredaway:sql-literal-ok
    }

    /// The columns the created_folders table has.
    static func folderColumns(_ db: SQLiteDatabase) throws -> Set<String> {
        Set(try db.rows("PRAGMA table_info(created_folders)").compactMap { $0.count > 1 ? $0[1].text : nil })   // squaredaway:sql-literal-ok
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

    /// Settles many steps that never started in one durable transaction (a cancelled run's tail).
    /// All or none: if it fails, the steps stay pending and recovery settles them later.
    func finishAll(_ ids: [UUID], _ state: State, message: String?) throws {
        guard !ids.isEmpty else { return }
        try write { db in
            for id in ids {
                try db.run("UPDATE entries SET state=?, message=? WHERE id=?",
                           [.text(state.rawValue), .init(message), .text(id.uuidString)])
            }
        }
    }

    func recordCreatedFolder(run: UUID, path: String, identity: FileIdentity) throws {
        try write { db in
            let n = try db.rows("SELECT COUNT(*) FROM created_folders WHERE run_id=?", [.text(run.uuidString)]).first?.first?.int ?? 0
            try db.run("INSERT INTO created_folders (run_id, position, path, device, inode, volume) VALUES (?, ?, ?, ?, ?, ?)",
                       [.text(run.uuidString), .int(n), .text(path), .int(identity.device), .init(identity.inode), .init(identity.volume?.uuidString)])
        }
    }

    func finishRun(_ id: UUID, completion: RunCompletion) throws {
        try write { db in
            try db.run("UPDATE runs SET state='finished', completion=? WHERE id=?", [.text(completion.rawValue), .text(id.uuidString)])
        }
    }

    // MARK: undo

    /// Adds a sentence to a step's message (a leftover the engine could not remove, F5).
    func noteOnEntry(_ id: UUID, _ text: String) throws {
        try write { db in
            try db.run("UPDATE entries SET message=COALESCE(message || ' ', '') || ? WHERE id=?", [.text(text), .text(id.uuidString)])
        }
    }

    func markUndone(_ id: UUID) throws {
        try write { db in try db.run("UPDATE entries SET state='undone' WHERE id=? AND state IN ('done','undoing')", [.text(id.uuidString)]) }
    }

    /// An undo step that could not run: the entry stays done, so a later undo can try again.
    func markUndoAbandoned(_ id: UUID) throws {
        try write { db in try db.run("UPDATE entries SET state='done' WHERE id=? AND state='undoing'", [.text(id.uuidString)]) }
    }

    /// The run counts as undone only when nothing in it is left to undo; a partial undo stays retryable.
    func markRunUndoneIfComplete(_ id: UUID) throws {
        try write { db in
            try db.run("""
                UPDATE runs SET is_undone = NOT EXISTS (
                  SELECT 1 FROM entries WHERE run_id=? AND state IN ('done','undoing')) WHERE id=?
                """, [.text(id.uuidString), .text(id.uuidString)])
        }
    }

    func createdFolders(run: UUID) throws -> [CreatedFolder] {
        try database().rows("SELECT path, device, inode, volume FROM created_folders WHERE run_id=? ORDER BY position",
                            [.text(run.uuidString)]).compactMap { row in
            guard let path = row[0].text, let device = row[1].int, let inode = row[2].int else { return nil }
            return CreatedFolder(path: path, device: device, inode: UInt64(bitPattern: inode), volume: row[3].text.flatMap(UUID.init(uuidString:)))
        }
    }

    // MARK: reading

    func run(id: UUID) throws -> Run? {
        try recoverIfIdle()
        return try loadRun(id: id)
    }

    /// Reads a stored run without settling anything first: no lease, no write (the undo preview, S17.1a).
    /// AS-026: a look creates and repairs nothing. With no connection open yet, a journal that does not exist
    /// means there is no such run (no folder or file is made), and a damaged one is reported, not set aside
    /// (undo and apply do that, under the lease).
    /// With no connection open yet, the existing file is opened READ-ONLY (AS-026 follow-up): no permission fix,
    /// no journal mode, no schema change or upgrade; an older schema is read as it is.
    func peekRun(id: UUID) throws -> Run? {
        if let db { return try loadRun(id: id, in: db) }
        let path = Paths.join(Paths.canonicalFolder(folder.path), "operations.sqlite")
        guard FileIdentity.exists(path) else { return nil }
        do {
            let look = try SQLiteDatabase(path: path, readOnly: true)
            let version = Int(try look.rows("PRAGMA user_version").first?.first?.int ?? 0)   // squaredaway:sql-literal-ok
            guard version <= Self.schemaVersion else {
                throw SquaredAwayError.operationLog(reason: "the operation log was written by a newer version of the app (schema \(version))")
            }
            guard version > 0 else { return nil }
            return try loadRun(id: id, in: look, schema: version)
        } catch let e as SQLiteDatabase.Failure {
            throw SquaredAwayError.operationLog(reason: e.isDamaged ? "the operation log cannot be read (it was left as it is)" : e.message)
        }
    }

    func recentRuns(limit: Int) throws -> [Run] {
        try recoverIfIdle()
        let ids = try database().rows("SELECT id FROM runs ORDER BY seq DESC LIMIT ?", [.int(Int64(max(0, limit)))])
        return try ids.compactMap { $0[0].text.flatMap(UUID.init(uuidString:)) }.compactMap { try loadRun(id: $0) }
    }

    private func loadRun(id: UUID) throws -> Run? {
        try loadRun(id: id, in: try database())
    }

    /// `schema`: the journal's version; columns a step gained in a later schema read as empty.
    private func loadRun(id: UUID, in db: SQLiteDatabase, schema: Int = schemaVersion) throws -> Run? {
        let tempInode = schema >= 2 ? "temp_inode" : "NULL", tempDevice = schema >= 3 ? "temp_device" : "NULL"
        let copyDevice = schema >= 4 ? "copy_device" : "NULL"
        let columns = schema >= 4 ? try Self.entryColumns(db) : []
        let copyVerified = columns.contains("copy_verified") ? "copy_verified" : "NULL"
        let originalKind = columns.contains("original_kind") ? "original_kind" : "NULL"
        let originalVolume = columns.contains("original_volume") ? "original_volume" : "NULL"
        let tempVolume = columns.contains("temp_volume") ? "temp_volume" : "NULL"
        let copyVolume = columns.contains("copy_volume") ? "copy_volume" : "NULL"
        guard let row = try db.rows("SELECT date, rule_set_name, state, completion, is_undone FROM runs WHERE id=?",
                                    [.text(id.uuidString)]).first else { return nil }
        let entries = try db.rows("""
            SELECT id, position, kind, from_path, to_path, tag, state, message, device, inode, result_identity,
                   temp_path, copy_inode, source_trash_path, cross_volume, tag_was_present, \(tempInode), \(tempDevice), \(copyDevice),
                   \(copyVerified), \(originalKind), \(originalVolume), \(tempVolume), \(copyVolume)
            FROM entries WHERE run_id=? ORDER BY position
            """, [.text(id.uuidString)]).map { r -> Entry in
            // An unreadable record must never look like something undo may act on.
            let state = r[6].text.flatMap(State.init(rawValue:)) ?? .needsRecovery
            return Entry(id: r[0].text.flatMap(UUID.init(uuidString:)) ?? UUID(), position: Int(r[1].int ?? 0),
                         kind: r[2].text ?? "?", fromPath: r[3].text ?? "", toPath: r[4].text, tag: r[5].text,
                         state: state, message: r[7].text, device: r[8].int, inode: r[9].int.map { UInt64(bitPattern: $0) },
                         resultIdentity: r[10].text.flatMap(Self.decode), tempPath: r[11].text,
                         copyInode: r[12].int.map { UInt64(bitPattern: $0) }, sourceTrashPath: r[13].text,
                         crossVolume: (r[14].int ?? 0) != 0, tagWasPresent: r[15].int.map { $0 != 0 },
                         tempInode: r[16].int.map { UInt64(bitPattern: $0) }, tempDevice: r[17].int, copyDevice: r[18].int,
                         copyVerified: (r[19].int ?? 0) != 0,
                         originalKind: r[20].text.flatMap { ["file", "folder", "link"].contains($0) ? $0 : nil },
                         originalVolume: r[21].text.flatMap(UUID.init(uuidString:)), tempVolume: r[22].text.flatMap(UUID.init(uuidString:)),
                         copyVolume: r[23].text.flatMap(UUID.init(uuidString:)))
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

    /// Readers settle interrupted work only when no run is in progress anywhere (the lease is free).
    /// Settles interrupted work if no run is in progress, with the folders added right now, so the engine's own
    /// leftover copy folders can be removed (SEC-053). Called by the undoer before it reads the journal.
    func recoverIdle(grants: UserFiles.Grants?) async throws {
        guard let lease = try MutationLease.tryAcquire(in: folder) else { return }
        defer { lease.release() }
        try await recoverInterrupted(grants: grants)
    }

    /// A plain read has no folder grants, so it settles from the journal and the disk but never acts on a
    /// user file (SEC-053): a leftover is left where it is and named in the step's message.
    private func recoverIfIdle() throws {
        guard let lease = try MutationLease.tryAcquire(in: folder) else { return }
        defer { lease.release() }
        _ = try settleInterrupted(canAct: false)
    }

    /// SR-D8 / SEC-021. Call holding the run lease, before any new change. While the lease is held no
    /// other process or engine is mid-run (the kernel drops a dead process's flock), so every run still
    /// marked running was interrupted, whatever its PID. Started steps are settled from the disk, pending
    /// ones become skipped, interrupted undo steps are settled the same way; the run closes as cancelled,
    /// or needsRecovery when a step's state cannot be proven.
    /// `grants`: a provider of the folders added right now, read by the choke point at the moment of each
    /// change (never a list frozen for the whole batch); nil means no user file is touched at all.
    func recoverInterrupted(grants: UserFiles.Grants?) async throws {
        let cleanups = try settleInterrupted(canAct: grants != nil)
        guard let grants else { return }
        // The engine's own leftover copy folders, each through the choke point; the step's message says what became of it.
        for (entryID, cleanup) in cleanups {
            let outcome = await Recovery.removeOwnCopyFolder(cleanup, grants: grants)
            try write { db in
                try db.run("UPDATE entries SET message=COALESCE(message, '') || ? WHERE id=?", [.text(outcome), .text(entryID.uuidString)])
            }
        }
        try await removeCopyFoldersOfFailedSteps(grants: grants)
    }

    /// AS-038 (chief: option two): a step that FAILED after making its copy folder left that folder behind (the
    /// refusal named it). Each time recovery runs with grants, such a folder that is still there is removed under
    /// the same proofs as an interrupted one: the engine's own name and place, the journaled volume and inode,
    /// nothing inside but this step's own copy, and (proved by the choke point) inside the folders added right now,
    /// so it goes once its folder is added again. The step stays failed; its message gains one true sentence.
    private func removeCopyFoldersOfFailedSteps(grants: @escaping UserFiles.Grants) async throws {
        let rows = try database().rows("""
            SELECT run_id, id FROM entries
            WHERE state='failed' AND cross_volume=1 AND temp_path IS NOT NULL AND temp_inode IS NOT NULL
            """)
        for row in rows {
            guard let runID = row[0].text.flatMap(UUID.init(uuidString:)), let entryID = row[1].text,
                  let entry = try loadRun(id: runID)?.entries.first(where: { $0.id.uuidString == entryID }),
                  case (let cleanup?, _) = Recovery.ownCopyFolder(entry, run: runID) else { continue }
            let outcome = await Recovery.tryRemoveOwnCopyFolder(cleanup, grants: grants)
            guard outcome.removed else { continue }   // still refused: it stays named as it was, and is tried again later
            try write { db in
                try db.run("UPDATE entries SET message=COALESCE(message || ' ', '') || ? WHERE id=?",
                           [.text("Later, once it could be checked, the unfinished copy at \(cleanup.temp) was moved to the Trash."), .text(entryID)])
            }
        }
    }

    /// The journal half of recovery: settles every interrupted step from the disk and changes no user file.
    /// Returns the leftover copy folders that may be removed (only when `canAct`; else the message says they stay).
    private func settleInterrupted(canAct: Bool) throws -> [(UUID, Recovery.Cleanup)] {
        var cleanups: [(UUID, Recovery.Cleanup)] = []
        let db = try database()
        // Unfinished steps in ANY run, including one already closed as needsRecovery when its last
        // bookkeeping write failed: under the lease nobody is mid-step, so each is settled from the disk.
        let open = try db.rows("""
            SELECT DISTINCT r.id FROM runs r JOIN entries e ON e.run_id = r.id
            WHERE r.state='running' OR e.state IN ('pending','started')
            """)
        for row in open {
            guard let id = row[0].text.flatMap(UUID.init(uuidString:)), !Self.isActive(id), let run = try loadRun(id: id) else { continue }
            var unproven = run.isFinished && run.completion == .needsRecovery
            for entry in run.entries where entry.state == .pending || entry.state == .started {
                var settled = entry.state == .pending
                    ? Recovery.Settled(state: .skipped, message: "Not run: the app stopped before this step.")
                    : Recovery.settle(entry, run: id)
                if let cleanup = settled.cleanup {
                    if canAct { cleanups.append((entry.id, cleanup)) }
                    else { settled.message = (settled.message ?? "") + cleanup.leftHere }
                }
                if settled.state == .needsRecovery { unproven = true }
                if let trash = settled.sourceTrashPath { try recordSourceTrash(entry.id, path: trash) }
                try finish(entry.id, settled.state, toPath: settled.toPath, message: settled.message, result: settled.result)
            }
            if !run.isFinished || unproven { try finishRun(id, completion: unproven ? .needsRecovery : .cancelled) }
        }
        for row in try db.rows("SELECT run_id, id FROM entries WHERE state='undoing'") {
            guard let runID = row[0].text.flatMap(UUID.init(uuidString:)), let entryID = row[1].text,
                  let entry = try loadRun(id: runID)?.entries.first(where: { $0.id.uuidString == entryID }) else { continue }
            // C1 (astra 00:06 (1)): the state and its sentence come from ONE look at the copy, so a copy on a disk that
            // is away, or one that cannot be read, is named with the state it caused.
            let (state, note) = Recovery.settledUndo(entry)
            try write { db in
                try db.run("UPDATE entries SET state=? WHERE id=?", [.text(state.rawValue), .text(entryID)])
                if let note {
                    try db.run("UPDATE entries SET message=COALESCE(message || ' ', '') || ? WHERE id=?", [.text(note), .text(entryID)])
                }
            }
        }
        if !prunedThisProcess {
            prunedThisProcess = true
            try pruneOldRuns(now: Date())
        }
        return cleanups
    }

    /// Runs past retention, in one transaction, then the WAL is checkpointed and truncated. Called once per
    /// process, after recovery and while the run lease is held, so no run is in progress anywhere.
    func pruneOldRuns(now: Date) throws {
        let cutoff = now.addingTimeInterval(-Self.retentionDays * 86_400).timeIntervalSince1970
        let doomed = """
            SELECT id FROM runs WHERE state='finished' AND completion != 'needsRecovery' AND date < ?
              AND seq NOT IN (SELECT seq FROM runs ORDER BY seq DESC LIMIT ?)
              AND NOT EXISTS (SELECT 1 FROM entries e WHERE e.run_id = runs.id
                              AND e.state IN ('pending','started','undoing','needsRecovery'))
            """
        let args: [SQLiteDatabase.Value] = [.double(cutoff), .int(Int64(Self.retentionMinimumRuns))]
        try write { db in
            // Journal rows only, never a user file. squaredaway:allow-delete
            try db.run("DELETE FROM created_folders WHERE run_id IN (\(doomed))", args)   // squaredaway:allow-delete
            try db.run("DELETE FROM entries WHERE run_id IN (\(doomed))", args)           // squaredaway:allow-delete
            try db.run("DELETE FROM runs WHERE id IN (\(doomed))", args)                  // squaredaway:allow-delete
        }
        _ = try? database().rows("PRAGMA wal_checkpoint(TRUNCATE)")   // squaredaway:sql-literal-ok
    }

    /// SEC-025: recorded before an undo step touches the disk, so an interrupted undo resumes correctly.
    func markUndoing(_ id: UUID) throws {
        try write { db in try db.run("UPDATE entries SET state='undoing' WHERE id=? AND state='done'", [.text(id.uuidString)]) }
    }
}
