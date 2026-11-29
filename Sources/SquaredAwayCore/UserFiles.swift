import Foundation

/// The one way SquaredAwayCore changes a user's file or folder: send it to the Trash, give it a new name or
/// place, or create a folder (chief 09:55). It closes, by construction, the class of bug where a fact was
/// checked, then an await or a journal write let the world change, then the action relied on the old fact.
///
/// Every action takes, at the call:
///  - `grants`, a provider of the folders added right now. It is read inside the action, and that read is the
///    action's last suspension point: from there to the system call nothing runs but the checks below.
///  - the object, named through a held folder handle plus its last name (only an item in the Trash, which
///    cannot be opened, is named by its canonical path), and the identity it must have: volume and inode.
///
/// Its last step before the system call re-proves, with no await in between: every handle is still at its
/// place, every canonical place is inside the added folders (or, for an item leaving the Trash, directly in a
/// Trash folder) and not protected, and the object at the name is that identity. If anything cannot be
/// proven it changes nothing and throws `Refused` with the reason. Nothing here deletes: the Trash is the
/// only way anything leaves, and renames never replace (RENAME_EXCL).
enum UserFiles {
    typealias Grants = @Sendable () async -> [URL]

    struct Refused: Error, LocalizedError {
        let reason: String
        init(_ reason: String) { self.reason = reason }
        var errorDescription: String? { reason }
    }

    /// The object was moved under a temporary name and could not be put back: the journal must say where it is.
    struct Stranded: Error, LocalizedError {
        let path: String
        let reason: String
        var errorDescription: String? { "It is now at \(path) (\(reason)); undo can put it back from there once checked." }
    }

    /// TEST SEAM, never set by the app: called synchronously between the two renames of a case-only rename, so a
    /// test can occupy both names and drive the Stranded branch (chief 10:55).
    nonisolated(unsafe) static var betweenCaseSteps: (() -> Void)?

    /// TEST SEAM, never set by the app: called synchronously between creating a copy's file and reading its
    /// identity, so a test can replace the name there (AC7).
    nonisolated(unsafe) static var betweenFileCreateAndIdentity: (() -> Void)?

    /// TEST SEAMS, never set by the app (AC8, AC9): between creating a folder and opening it, and between copying a
    /// link and reading its identity, so a test can replace the name there.
    nonisolated(unsafe) static var betweenFolderCreateAndOpen: (() -> Void)?
    nonisolated(unsafe) static var betweenLinkCopyAndIdentity: (() -> Void)?

    /// What a folder may hold when it goes to the Trash, checked after the grants read, right before the call.
    /// Except for `.anything`, the folder itself must also carry no extended attribute but the system's own, so
    /// what goes to the Trash as the engine's is accounted for all the way down (AC8).
    enum Contents: Sendable {
        case anything
        case nothingBut(Set<String>)                       // e.g. [".DS_Store"]: an empty folder in all but that
        /// Empty, or only this child by its journaled identity, decided from what the child IS on its own descriptor
        /// (X1): a regular file passes on that identity (it was read from the descriptor of the O_EXCL create that made
        /// it, AC7: the one kind of item the engine can prove it made itself); a folder only if proved EMPTY without
        /// attributes; a link never (no source to compare it with).
        case atMost(name: String, identity: FileIdentity)
        /// Empty, or only this child, a folder or a link, which no system call returns a descriptor for when it is
        /// made. So it is never taken as the engine's because a creation call succeeded: at the moment of the
        /// Trash it must be PROVED EQUAL to the step's source (FileOps.provedCopy), read through a handle opened
        /// right then, inside the current grants (`sourceIn`), and proved to be `original` by volume and inode.
        /// A folder proved EMPTY, with no attribute of anyone's, needs no source. Anything else is left.
        case atMostCopyOf(name: String, identity: FileIdentity, source: String, original: FileIdentity, sourceIn: Containment)

        func allows(_ names: [String], child: (String) -> FileIdentity?) -> Bool {
            switch self {
            case .anything: return true
            case .nothingBut(let allowed): return names.allSatisfy(allowed.contains)
            case .atMost(let name, let identity), .atMostCopyOf(let name, let identity, _, _, _):
                return names.isEmpty || (names.count == 1 && Paths.sameBytes(names[0], name) && child(name)?.isSameItem(identity) == true)
            }
        }

        var isOwnCopyRule: Bool {
            switch self {
            case .atMost, .atMostCopyOf: return true
            case .anything, .nothingBut: return false
            }
        }
    }

    /// Where an object may be for the action to touch it.
    enum Containment: Sendable {
        case added   // inside the folders added right now, and not a protected place
        case trash   // directly inside the Trash folder of its own volume (undo putting an item back)
    }

    /// An object named through a held folder and its last name, or (Trash only) by its canonical path.
    struct Place {
        let folder: FileOps.Folder?
        let name: String
        private let trashPath: String?
        /// For a Trash place: a folder held open on the item's volume, through which its identity is asked (see
        /// FileIdentity.of); without one, a Trash place has no volume and proves nothing.
        let witness: FileOps.Folder?

        init(in folder: FileOps.Folder, _ name: String) { self.folder = folder; self.name = name; trashPath = nil; witness = nil }
        /// Only for an item directly in a Trash folder, which can be renamed out of but not opened.
        init(inTrash path: String, witness: FileOps.Folder? = nil) {
            folder = nil; name = Paths.lastComponent(path); trashPath = Paths.canonicalItem(Paths.standardized(path))
            self.witness = witness
        }

        /// The canonical location, as the kernel resolves it now.
        var canonical: String { folder.map { Paths.join($0.realPath, name) } ?? trashPath ?? "" }

        /// The identity found at the place now, without following a link.
        var identityNow: FileIdentity? { folder.map { FileOps.identity(in: $0, name) } ?? FileIdentity.of(canonical, witness: witness) }
    }

    // MARK: actions

    /// Sends the object to the Trash and returns where it went.
    /// `contents`: for a folder, what it may hold; decided here, after the grants read (AC2, AS-030).
    @discardableResult
    static func trash(_ place: Place, expected: FileIdentity, from containment: Containment = .added,
                      contents: Contents = .anything, grants: Grants) async throws -> String? {
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try prove(place, expected: expected, containment: containment, gate: gate)
        if case .anything = contents {} else {
            guard let folder = place.folder, let inside = FileOps.contents(of: place.name, in: folder, expected: expected),
                  contents.allows(inside.names, child: inside.identity),
                  accounted(contents, in: folder, place.name, expected: expected, empty: inside.names.isEmpty, gate: gate) else {
                if contents.isOwnCopyRule {
                    throw Refused("\(place.canonical) holds something that is not proved to be only this step's own copy, so it was left where it is.")
                }
                throw Refused("\(place.canonical) holds something this app cannot prove is its own, so it was left where it is.")
            }
        }
        do { return try FileOps.trash(place.canonical) }
        catch { throw Refused("\(place.canonical) could not be moved to the Trash: \(error.localizedDescription)") }
    }

    /// Gives the object `name` inside `folder`, never replacing anything there.
    static func rename(_ place: Place, expected: FileIdentity, from containment: Containment,
                       into folder: FileOps.Folder, name: String, grants: Grants) async throws {
        try FileOps.requireOneComponent(name)
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try prove(place, expected: expected, containment: containment, gate: gate)
        try proveTarget(folder, name, gate: gate)
        if let held = place.folder { try FileOps.renameExclusive(held, place.name, folder, name) }
        else { try FileOps.renameExclusive(path: place.canonical, folder, name) }
    }

    /// A case-only rename (AC3): the object goes to `temp` and then to `name` inside `folder` with ONE grants read;
    /// both steps are proved before the first, and nothing awaits between them. If the second step fails the
    /// first is undone at once; only if that fails too does it throw `Stranded`, naming where the object is.
    static func renameThroughTemporary(_ place: Place, expected: FileIdentity, from containment: Containment,
                                       temp: String, into folder: FileOps.Folder, name: String, grants: Grants) async throws {
        try FileOps.requireOneComponent(temp)
        try FileOps.requireOneComponent(name)
        guard let held = place.folder else { throw Refused("\(place.canonical) cannot be renamed in two steps without its folder.") }
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try prove(place, expected: expected, containment: containment, gate: gate)
        try proveTarget(held, temp, gate: gate)
        try proveTarget(folder, name, gate: gate)
        try FileOps.renameExclusive(held, place.name, held, temp)
        betweenCaseSteps?()
        do { try FileOps.renameExclusive(held, temp, folder, name) }
        catch {
            do { try FileOps.renameExclusive(held, temp, held, place.name) }
            catch { throw Stranded(path: Paths.join(held.realPath, temp), reason: error.localizedDescription) }
            throw error
        }
    }

    /// Copies the object, verified (bytes, attributes, link text), into `folder`, which must be the engine's own
    /// folder of identity `folderIdentity`, under `name` (AC1: a copy writes into the user's folders, so it is
    /// an action like any other). Returns the copy's identity.
    /// `target`: for a regular file, the empty file `makeFile` made (and the caller journaled) to copy into, so
    /// even a half-written copy is provably the engine's own; nil for a folder or a link, which are copied whole.
    static func copy(_ place: Place, expected: FileIdentity, from containment: Containment,
                     into folder: FileOps.Folder, folderIdentity: FileIdentity, name: String, target: FileIdentity?,
                     grants: Grants) async throws -> FileIdentity {
        try FileOps.requireOneComponent(name)
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try prove(place, expected: expected, containment: containment, gate: gate)
        guard folder.isStillAtItsPlace, let own = FileOps.identity(in: folder), own.isSameItem(folderIdentity) else {
            throw Refused("The folder for the copy at \(folder.realPath) was moved or replaced, so nothing was copied.")
        }
        if let refusal = FileOps.uncheckableVolume(fd: folder.fd) { throw Refused(refusal) }   // X4, on the copy folder's handle
        let destination = Paths.join(folder.realPath, name)
        guard gate.isGranted(canonical: destination), !ProtectedPaths.isProtectedDestination(destination) else {
            throw Refused("\(destination) is not inside the folders you added, so nothing was copied.")
        }
        if let target, target.isDirectory {
            try FileOps.copyFolderVerified(from: place, expected: expected, into: folder, name, target: target)
        } else if let target {
            try FileOps.copyFileVerified(from: place, expected: expected, into: folder, name, target: target)
        } else if expected.isSymlink {
            // AC9: a link's copy returns no descriptor when it is made, so what is returned is the link PROVED EQUAL
            // to the original, not proved made by this call: the copy and the original are opened as links, without
            // blocking, both required to be links and the original to be `expected` before anything is read, then
            // text and attributes compared on those two descriptors, and the identity taken from the copy's. (The
            // whole-item copy still compares by path first; the proof that counts is the one on the descriptors.)
            try FileOps.copyVerified(from: place.canonical, to: destination)
            betweenLinkCopyAndIdentity?()
            return try FileOps.linkIdentity(of: name, in: folder, sameAs: place, expected: expected)
        } else {
            try FileOps.copyVerified(from: place.canonical, to: destination)
        }
        guard let copy = FileOps.identity(in: folder, name) else { throw Refused("The copy at \(destination) disappeared.") }
        // (b): what gets published is exactly the file or folder made and journaled for this copy.
        if let target, !copy.isSameItem(target) { throw Refused("The copy at \(destination) is not the one this step made.") }
        return copy
    }

    /// Creates an empty file `name` inside `folder` (the engine's own copy folder) and returns its identity.
    static func makeFile(_ name: String, in folder: FileOps.Folder, grants: Grants) async throws -> FileIdentity {
        try FileOps.requireOneComponent(name)
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try proveTarget(folder, name, gate: gate)
        let fd = openat(folder.fd, name, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Refused("The file for the copy could not be made in \(folder.realPath): \(FileOps.errnoText()).") }
        defer { close(fd) }
        betweenFileCreateAndIdentity?()
        // AC7: the identity of the file THIS call created, read from its own descriptor, never by name: whatever
        // the name points at by now, what is journaled as the copy target is the engine's own file. The copy then
        // reopens it by name and must find exactly this identity, or refuses.
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, let made = FileOps.identity(ofOpened: fd) else {
            throw Refused("The file for the copy could not be read.")
        }
        return made
    }

    /// Creates the folder `name` inside `folder` and returns it opened, with its identity.
    /// AC8 (narrowed, chief 15:10 and 15:30): no system call creates a folder and returns a handle to it, so this
    /// proves what can be proved on every volume and claims no more: mkdirat succeeded (nothing was at the name),
    /// and what the handle opened right after holds is a folder PROVED EMPTY, owned by this user where the volume
    /// keeps ownership. It does NOT prove the folder is the one mkdirat made: an empty folder put there in between
    /// would pass, and holds nothing of anyone's. Nothing is ever sent to the Trash on the strength of this alone
    /// (see Contents). No mode or birth-time test: exFAT, FAT and SMB report neither as APFS does (AS-048).
    static func makeFolder(_ name: String, in folder: FileOps.Folder, mode: mode_t = 0o777,
                           grants: Grants) async throws -> (FileOps.Folder, FileIdentity) {
        try FileOps.requireOneComponent(name)
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try proveTarget(folder, name, gate: gate)
        guard mkdirat(folder.fd, name, mode) == 0 else {
            throw Refused("The folder \(Paths.join(folder.realPath, name)) could not be created: \(FileOps.errnoText()).")
        }
        betweenFolderCreateAndOpen?()
        let fd = openat(folder.fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw Refused("The new folder \(Paths.join(folder.realPath, name)) could not be opened: \(FileOps.errnoText()).") }
        let made = try FileOps.Folder(fd: fd)
        var st = stat(), volume = statfs()
        let keepsOwners = fstatfs(made.fd, &volume) == 0 && volume.f_flags & UInt32(MNT_IGNORE_OWNERSHIP) == 0
        guard fstat(made.fd, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, !keepsOwners || st.st_uid == geteuid() else {
            throw Refused("The folder at \(made.realPath) is not a folder of this user's, so it was left alone and nothing was put into it.")
        }
        guard let inside = FileOps.names(inOpened: made), inside.isEmpty else {
            throw Refused("The folder at \(made.realPath) was not empty when this step opened it, so it was left alone and nothing was put into it.")
        }
        guard let identity = FileOps.identity(in: made) else { throw Refused("The new folder \(made.realPath) could not be read.") }
        return (made, identity)
    }

    // MARK: proofs (synchronous: nothing can run between them and the system call)

    /// The object is where it is meant to be, may be acted on from there, and is the expected one.
    private static func prove(_ place: Place, expected: FileIdentity, containment: Containment, gate: SafetyGate) throws {
        if let folder = place.folder, !folder.isStillAtItsPlace {
            throw Refused("The folder \(folder.realPath) was moved, so nothing in it was changed.")
        }
        let real = place.canonical
        switch containment {
        case .added:
            guard place.folder != nil else { throw Refused("\(real) cannot be checked through its folder, so it was left alone.") }
            guard gate.isGranted(canonical: real), !ProtectedPaths.isProtectedItem(real) else {
                throw Refused("\(real) is not inside the folders you added, so it was left alone.")
            }
        case .trash:
            guard Mover.isDirectlyInTrash(real) else { throw Refused("\(real) is not in the Trash, so it was left alone.") }
        }
        guard let now = place.identityNow, now.isSameItem(expected) else {
            throw Refused("The item at \(real) is not the one that was checked, so it was left alone.")
        }
        // X4 (AS-054): the volume is asked here too, after the last await, on the handle the change goes through (for
        // a Trash place, the folder held on its volume), so undo, recovery and cleanup are refused like apply.
        if let refusal = (place.folder ?? place.witness).map({ FileOps.uncheckableVolume(fd: $0.fd) }) ?? FileOps.uncheckableVolume(atPath: Paths.parent(real)) {
            throw Refused(refusal)
        }
    }

    /// AC8 (narrowed): the folder about to go to the Trash, and what it holds, are accounted for all the way down,
    /// here, after the grants read with nothing awaited since. The folder itself carries no extended attribute but
    /// the system's own. For `.atMostCopyOf`, its one child is opened now (never followed, without blocking) and
    /// must be the journaled identity, and is then either a folder PROVED EMPTY without attributes, or PROVED EQUAL
    /// to the source opened now inside the current grants and proved to be the original. Missing, replaced,
    /// ungranted or unreadable source: not accounted, so the caller leaves the folder and names it.
    private static func accounted(_ contents: Contents, in folder: FileOps.Folder, _ name: String, expected: FileIdentity,
                                  empty: Bool, gate: SafetyGate) -> Bool {
        guard let box = FileOps.openChild(folder.fd, name) else { return false }
        defer { close(box) }
        guard FileOps.identity(ofOpened: box)?.isSameItem(expected) == true, FileOps.userAttributes(box)?.isEmpty == true else { return false }
        let childName: String, childIdentity: FileIdentity, source: (path: String, original: FileIdentity, in: Containment)?
        switch contents {
        case .atMost(let name, let identity): (childName, childIdentity, source) = (name, identity, nil)
        case .atMostCopyOf(let name, let identity, let path, let original, let sourceIn):
            (childName, childIdentity, source) = (name, identity, (path, original, sourceIn))
        case .anything, .nothingBut: return true
        }
        guard !empty else { return true }
        guard let child = FileOps.openChild(box, childName) else { return false }
        defer { close(child) }
        // X1: which proof applies is decided HERE, from the child's own descriptor, never from a flag a caller derived.
        var st = stat()
        guard fstat(child, &st) == 0, FileOps.identity(ofOpened: child)?.isSameItem(childIdentity) == true else { return false }
        switch st.st_mode & S_IFMT {
        case S_IFREG: return true
        case S_IFDIR:
            if FileOps.listNames(child)?.isEmpty == true, FileOps.userAttributes(child)?.isEmpty == true { return true }
        case S_IFLNK: break
        default: return false
        }
        guard let source, let original = openSource(source.path, expected: source.original, containment: source.in, gate: gate) else { return false }
        defer { close(original) }
        return FileOps.provedCopy(child, of: original)
    }

    /// The step's source, opened now: its folder by its canonical spelling (no link followed), its canonical place
    /// inside the folders added right now and not protected (or, for `.trash`, directly in a Trash folder), the
    /// item itself opened as what it is, without following or blocking, and proved to be `expected`.
    private static func openSource(_ path: String, expected: FileIdentity, containment: Containment, gate: SafetyGate) -> Int32? {
        let spelled = Paths.standardized(path)
        guard let parent = try? FileOps.openFolder(Paths.parent(spelled)) else { return nil }
        let name = Paths.lastComponent(spelled)
        let real = Paths.join(parent.realPath, name)
        switch containment {
        case .added: guard gate.isGranted(canonical: real), !ProtectedPaths.isProtectedItem(real) else { return nil }
        case .trash: guard Mover.isDirectlyInTrash(real) else { return nil }
        }
        guard let fd = FileOps.openChild(parent.fd, name) else { return nil }
        guard FileOps.identity(ofOpened: fd)?.isSameItem(expected) == true else { close(fd); return nil }
        return fd
    }

    /// `name` inside `folder` is a place the engine may put something.
    private static func proveTarget(_ folder: FileOps.Folder, _ name: String, gate: SafetyGate) throws {
        guard folder.isStillAtItsPlace else { throw Refused("The folder \(folder.realPath) was moved, so nothing was put into it.") }
        if let refusal = FileOps.uncheckableVolume(fd: folder.fd) { throw Refused(refusal) }   // X4, on the target's handle
        let target = Paths.join(folder.realPath, name)
        guard gate.isGranted(canonical: target), !ProtectedPaths.isProtectedDestination(target) else {
            throw Refused("\(target) is not inside the folders you added, so nothing was put there.")
        }
    }
}
