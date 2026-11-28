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
    @discardableResult
    static func trash(_ place: Place, expected: FileIdentity, from containment: Containment = .added,
                      grants: Grants) async throws -> String? {
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try prove(place, expected: expected, containment: containment, gate: gate)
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

    /// Creates the folder `name` inside `folder` and returns it opened, with its identity.
    static func makeFolder(_ name: String, in folder: FileOps.Folder, mode: mode_t = 0o777,
                           grants: Grants) async throws -> (FileOps.Folder, FileIdentity) {
        try FileOps.requireOneComponent(name)
        let gate = SafetyGate(grantedRoots: await grants())   // the last await
        try proveTarget(folder, name, gate: gate)
        guard mkdirat(folder.fd, name, mode) == 0 else {
            throw Refused("The folder \(Paths.join(folder.realPath, name)) could not be created: \(FileOps.errnoText()).")
        }
        let fd = openat(folder.fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Refused("The new folder \(Paths.join(folder.realPath, name)) could not be opened: \(FileOps.errnoText()).") }
        let made = try FileOps.Folder(fd: fd)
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
