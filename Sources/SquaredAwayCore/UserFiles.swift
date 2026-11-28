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
    enum Contents: Sendable {
        case anything
        case nothingBut(Set<String>)                       // e.g. [".DS_Store"]: an empty folder in all but that
        case atMost(name: String, identity: FileIdentity)  // empty, or only the engine's own verified child

        func allows(_ names: [String], child: (String) -> FileIdentity?) -> Bool {
            switch self {
            case .anything: return true
            case .nothingBut(let allowed): return names.allSatisfy(allowed.contains)
            case .atMost(let name, let identity):
                return names.isEmpty || (names.count == 1 && Paths.sameBytes(names[0], name) && child(name)?.isSameItem(identity) == true)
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

        init(in folder: FileOps.Folder, _ name: String) { self.folder = folder; self.name = name; trashPath = nil }
        /// Only for an item directly in a Trash folder, which can be renamed out of but not opened.
        init(inTrash path: String) {
            folder = nil; name = Paths.lastComponent(path); trashPath = Paths.canonicalItem(Paths.standardized(path))
        }

        /// The canonical location, as the kernel resolves it now.
        var canonical: String { folder.map { Paths.join($0.realPath, name) } ?? trashPath ?? "" }

        /// The identity found at the place now, without following a link.
        var identityNow: FileIdentity? { folder.map { FileOps.identity(in: $0, name) } ?? FileIdentity.of(canonical) }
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
                  contents.allows(inside.names, child: inside.identity) else {
                if case .atMost = contents {
                    throw Refused("\(place.canonical) holds something this step did not put there, so it was left where it is.")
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
        let destination = Paths.join(folder.realPath, name)
        guard gate.isGranted(canonical: destination), !ProtectedPaths.isProtectedDestination(destination) else {
            throw Refused("\(destination) is not inside the folders you added, so nothing was copied.")
        }
        if let target, target.isDirectory {
            try FileOps.copyFolderVerified(from: place, expected: expected, into: folder, name, target: target)
        } else if let target {
            try FileOps.copyFileVerified(from: place, expected: expected, into: folder, name, target: target)
        } else if expected.isSymlink {
            // AC9: a link's copy is verified and identified as ONE object: opened itself (O_SYMLINK), required to be
            // a link whose text is the original's, and its identity taken from that same descriptor.
            try FileOps.copyVerified(from: place.canonical, to: destination)
            betweenLinkCopyAndIdentity?()
            let linkCopy = try FileOps.linkIdentity(of: name, in: folder, sameTextAs: place)
            if let target, !linkCopy.isSameItem(target) { throw Refused("The copy at \(destination) is not the one this step made.") }
            return linkCopy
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
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { throw Refused("The file for the copy could not be read.") }
        return FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino), isDirectory: false, isSymlink: false)
    }

    /// Creates the folder `name` inside `folder` and returns it opened, with its identity.
    static func makeFolder(_ name: String, in folder: FileOps.Folder, mode: mode_t = 0o777,
                           grants: Grants) async throws -> (FileOps.Folder, FileIdentity) {
        try FileOps.requireOneComponent(name)
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try proveTarget(folder, name, gate: gate)
        var began = timespec()
        clock_gettime(CLOCK_REALTIME, &began)
        guard mkdirat(folder.fd, name, mode) == 0 else {
            throw Refused("The folder \(Paths.join(folder.realPath, name)) could not be created: \(FileOps.errnoText()).")
        }
        betweenFolderCreateAndOpen?()
        let fd = openat(folder.fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Refused("The new folder \(Paths.join(folder.realPath, name)) could not be opened: \(FileOps.errnoText()).") }
        let made = try FileOps.Folder(fd: fd)
        // AC8: a folder cannot be created and held in one call, so what was opened must prove, on its own handle,
        // that it is the one this call made and holds nothing of the user's: empty, owned by this user, no wider
        // mode than asked, and (where the volume records it) born no earlier than this call began.
        var st = stat()
        guard fstat(made.fd, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid == geteuid(),
              (st.st_mode & 0o7777) & ~mode == 0,
              st.st_birthtimespec.tv_sec == 0 || st.st_birthtimespec.tv_sec >= began.tv_sec - 1,
              let inside = FileOps.names(inOpened: made), inside.isEmpty else {
            throw Refused("The folder at \(made.realPath) is not the one this step just made, so it was left alone.")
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
    }

    /// `name` inside `folder` is a place the engine may put something.
    private static func proveTarget(_ folder: FileOps.Folder, _ name: String, gate: SafetyGate) throws {
        guard folder.isStillAtItsPlace else { throw Refused("The folder \(folder.realPath) was moved, so nothing was put into it.") }
        let target = Paths.join(folder.realPath, name)
        guard gate.isGranted(canonical: target), !ProtectedPaths.isProtectedDestination(target) else {
            throw Refused("\(target) is not inside the folders you added, so nothing was put there.")
        }
    }
}
