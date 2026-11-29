import Foundation
import Darwin

/// The only code that changes the disk. Moves happen between open directory handles whose real
/// locations were checked, so swapping a folder for a symlink after the check cannot redirect them,
/// and every rename is RENAME_EXCL, so nothing is ever overwritten. Removal means the Trash.
enum FileOps {
    struct Failure: Error, LocalizedError {
        let message: String
        let code: Int32
        init(_ message: String, code: Int32 = 0) { self.message = message; self.code = code }
        var errorDescription: String? { message }
    }

    /// An open directory and where it really is.
    final class Folder {
        let fd: Int32
        let realPath: String
        let device: Int64
        /// The UUID of the volume this handle is on, read through the handle when it was opened. The handle holds that
        /// volume: while it is open no other disk can take its place under it (AS-051/AS-052).
        let volume: UUID?
        init(fd: Int32) throws {
            self.fd = fd
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            var st = stat()
            guard fcntl(fd, F_GETPATH, &buffer) == 0, fstat(fd, &st) == 0 else {
                close(fd)
                throw Failure("A folder's location could not be read.")
            }
            realPath = String(cString: buffer)
            device = Int64(st.st_dev)
            volume = FileOps.volumeUUID(fd: fd)
        }
        deinit { close(fd) }

        /// The folder this handle holds is still at the place it was opened at (a folder moved away keeps
        /// its handle, so a step must ask before acting through it).
        var isStillAtItsPlace: Bool {
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return false }
            return Paths.sameBytes(String(cString: buffer), realPath)
        }
    }

    static func errnoText() -> String { String(cString: strerror(errno)) }

    /// AS-051/AS-052: the UUID of the volume a descriptor is on (getattrlist ATTR_VOL_UUID, through the descriptor),
    /// or nil if the volume does not report one or reports all zeros. With an inode it identifies an item across an
    /// unplug; the device number does not (it changes when a disk comes back, and is handed to another disk).
    static func volumeUUID(fd: Int32) -> UUID? {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        list.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_UUID)
        // u_int32_t length, attribute_set_t (five u_int32_t) of what was returned, then the uuid_t.
        var buffer = [UInt8](repeating: 0, count: 64)
        let answered = withUnsafeMutablePointer(to: &list) { listPointer in
            buffer.withUnsafeMutableBytes { fgetattrlist(fd, UnsafeMutableRawPointer(listPointer), $0.baseAddress!, $0.count, 0) }
        }
        return answer(answered, buffer, uuidAt: 24)
    }

    /// ONE observation of the item at `path` (its last component not followed): its stat and its volume's UUID, so the
    /// two belong together (astra 19:07, chief 19:10). Through the parent FOLDER's handle (fstatat on it, the UUID the
    /// handle's own, only if the item's device number is the handle's), never by opening the item. A parent this process
    /// may not open (the Trash, in the sandbox) is asked through `witness`, a folder held open on the volume the item
    /// should be on: lstat while that handle is held (a mounted volume's number is not handed to another disk while a
    /// handle on it is open), and the handle asked again afterwards. Otherwise the stat comes without a volume.
    static func observe(_ path: String, witness: Folder? = nil) -> (stat, UUID?)? {
        let name = Paths.lastComponent(path)
        var st = stat()
        if (try? requireOneComponent(name)) != nil {
            let fd = open(Paths.parent(path), O_RDONLY | O_DIRECTORY | O_NONBLOCK | O_CLOEXEC)
            if fd >= 0 {
                guard let folder = try? Folder(fd: fd), fstatat(folder.fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
                return (st, Int64(st.st_dev) == folder.device ? folder.volume : nil)
            }
        }
        guard lstat(path, &st) == 0 else { return nil }
        guard let witness, Int64(st.st_dev) == witness.device, let held = witness.volume, volumeUUID(fd: witness.fd) == held else { return (st, nil) }
        return (st, held)
    }

    /// C1 (astra 23:59, chief 00:01; the plan as agreed with fable-review 00:05 and astra 00:06): what is at `path`
    /// now, for deciding whether an item recorded on the volume `volume` (by its UUID) is GONE. Read-only.
    enum Look: Sendable {
        /// The kernel answered ENOENT for it through a folder held open on `volume`, and the recorded path still
        /// leads to that same folder (its volume and inode) with the same names missing below it.
        case absent
        /// An item at the name, on the held folder's own device, so with the held folder's UUID, and the recorded path
        /// still leads to that same folder (C2). A different item proved there is not the record's; it is left alone.
        case present(FileIdentity)
        /// The folder there now is on another disk, by its UUID: the record's disk is not plugged in there.
        case away
        /// Anything else: a folder that cannot be opened, any error but ENOENT, a disk that does not say which disk
        /// it is, another disk mounted at the name, or a path that changed while it was checked. The reason, for
        /// the step's message.
        case unknown(String)
    }

    /// TEST SEAM, never set by the app (C1): called with the path being looked at, once its folder is held and
    /// before the item is asked. It may change the disk there, or answer in the kernel's place (an errno, or a
    /// folder whose disk gives no UUID), so a test reaches every outcome on one volume.
    enum LookFault: Sendable { case error(Int32), noVolume }
    nonisolated(unsafe) static var lookSeam: ((String) -> LookFault?)?

    /// See `Look`. The folders on the way are opened the way every action opens them (`nearestExistingFolder`: the
    /// canonical spelling, O_NOFOLLOW_ANY, walking up only past ENOENT), so a link never redirects the look and a
    /// folder that cannot be opened is never taken as missing. Below the deepest folder that opens, only the next
    /// name is asked, through that same held handle proved on `volume` (astra 00:06): ENOENT there answers for the
    /// whole path; something found there that the walk did not find means the path changed. Either answer counts only
    /// once the recorded path, opened again, still leads to the held folder (C2); otherwise it is unknown.
    static func look(_ path: String, onVolume volume: UUID?) -> Look {
        guard let volume else { return .unknown("this change was saved without a disk name, by an older version") }
        let spelled = Paths.standardized(path), parent = Paths.parent(spelled), name = Paths.lastComponent(spelled)
        guard (try? requireOneComponent(name)) != nil else { return .unknown("its name looks unsafe") }
        guard Paths.isTrustworthyFolder(parent) else { return .unknown("a broken link is on the way to it") }
        let walked: (Folder, missing: [String])
        do { walked = try nearestExistingFolder(parent) } catch { return .unknown(clause(error)) }
        let held = walked.0, missing = walked.missing
        let fault = lookSeam?(spelled)
        if case .noVolume? = fault { return .unknown("the disk at \(held.realPath) cannot be told apart from other disks") }
        guard let heldVolume = held.volume else { return .unknown("the disk at \(held.realPath) cannot be told apart from other disks") }
        guard heldVolume == volume else { return .away }
        let next = missing.first ?? name
        var st = stat()
        let answer: Int32
        if case .error(let injected)? = fault { answer = injected }
        else { answer = fstatat(held.fd, next, &st, AT_SYMLINK_NOFOLLOW) == 0 ? 0 : errno }
        // fable-review (C), and C2 (astra 04:59, chief 05:02; the plan as agreed with fable-review 05:03 and astra 05:03):
        // an answer about the name is about the RECORDED path only while that path, opened again the same way, still
        // leads to the held folder (its volume and inode) with the same names missing below it (the walk-up case
        // included). BOTH definite answers need it: absent, and present (a different item, or the record's own seen
        // through a folder that is no longer at that path). A change after this check is not seen; that limit stays.
        func stillLeadsToHeld() -> Bool {
            guard let again = try? nearestExistingFolder(parent), again.missing.count == missing.count,
                  zip(again.missing, missing).allSatisfy({ Paths.sameBytes($0, $1) }),
                  let now = identity(in: again.0), let before = identity(in: held), now.isSameItem(before) else {
                return false
            }
            return true
        }
        switch answer {
        case 0:
            guard missing.isEmpty else { return .unknown("\(Paths.join(held.realPath, next)) appeared while it was checked") }
            guard Int64(st.st_dev) == held.device else { return .unknown("another disk is mounted at \(spelled)") }
            guard stillLeadsToHeld() else { return .unknown("\(held.realPath) changed while it was checked") }
            let type = st.st_mode & S_IFMT
            return .present(FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino), isDirectory: type == S_IFDIR,
                                         isSymlink: type == S_IFLNK, volume: heldVolume))
        case ENOENT:
            guard stillLeadsToHeld() else { return .unknown("\(held.realPath) changed while it was checked") }
            return .absent
        default:
            return .unknown(String(cString: strerror(answer)))
        }
    }

    /// A refusal's sentence as a clause inside another sentence: no capital, no full stop.
    private static func clause(_ error: Error) -> String {
        var text = error.localizedDescription
        if text.last == "." { text.removeLast() }
        return text.prefix(1).lowercased() + text.dropFirst()
    }

    /// The UUID in a getattrlist answer laid out as above, only if the volume says it returned one, and not all zeros.
    private static func answer(_ answered: Int32, _ buffer: [UInt8], uuidAt offset: Int) -> UUID? {
        guard answered == 0, buffer.count >= offset + 16 else { return nil }
        let length = buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 0, as: UInt32.self) }
        let returnedVolume = buffer.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self) }
        guard length >= UInt32(offset + 16), returnedVolume & UInt32(ATTR_VOL_UUID) != 0 else { return nil }
        let bytes = Array(buffer[offset..<(offset + 16)])
        guard bytes.contains(where: { $0 != 0 }) else { return nil }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    /// AS-048 and X4 (chief 15:57 and 16:10, for v1): the engine's proofs need two things from a volume, and asks
    /// the volume for them rather than going by its format's name: identities that stay the same for the life of an
    /// item (VOL_CAP_FMT_PERSISTENTOBJECTIDS; on exFAT and FAT a new file's number changes once bytes are written)
    /// and a rename that refuses to replace (VOL_CAP_INT_RENAME_EXCL). A volume that lacks either, or does not say,
    /// or cannot be asked, is refused for every step that touches it, before anything is made or changed there.
    /// Returns the sentence for the refusal, or nil for a volume the engine can check. `fd`: anything on that volume.
    static func uncheckableVolume(fd: Int32) -> String? {
        var volume = statfs()
        guard fstatfs(fd, &volume) == 0 else { return volumeRefusal(nil) }
        return capabilities(fgetattrlist, fd, volume)
    }

    /// The same for a FOLDER's path: the nearest existing folder at or above it decides (a folder still to be made
    /// would be made on that volume). X5: callers pass the folder an item is in, never the item, and only a folder
    /// is ever opened here (O_DIRECTORY): an item (an iCloud placeholder, a device, a pipe) is never opened by a
    /// preview or a preflight; anything else is asked by path without following and without opening it.
    static func uncheckableVolume(atPath path: String) -> String? {
        var p = Paths.standardized(path), volume = statfs()
        while statfs(p, &volume) != 0 {
            guard p != "/", !p.isEmpty else { return volumeRefusal(nil) }
            p = Paths.parent(p)
        }
        let fd = open(p, O_RDONLY | O_DIRECTORY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            return p.withCString { cPath in
                capabilities({ _, list, buffer, size, _ in getattrlist(cPath, list, buffer, size, UInt32(FSOPT_NOFOLLOW)) }, -1, volume)
            }
        }
        defer { close(fd) }
        var now = statfs()
        guard fstatfs(fd, &now) == 0 else { return volumeRefusal(nil) }
        return capabilities(fgetattrlist, fd, now)
    }

    private static func capabilities(_ ask: (Int32, UnsafeMutableRawPointer, UnsafeMutableRawPointer, Int, UInt32) -> Int32,
                                     _ fd: Int32, _ volume: statfs) -> String? {
        var copy = volume
        let type = withUnsafePointer(to: &copy.f_fstypename) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        list.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_CAPABILITIES) | attrgroup_t(ATTR_VOL_UUID)
        // u_int32_t length, attribute_set_t (five u_int32_t) of what was returned, vol_capabilities_attr_t
        // (capabilities[4], valid[4]), then the uuid_t: 72 bytes.
        var buffer = [UInt32](repeating: 0, count: 24)
        let answered = withUnsafeMutablePointer(to: &list) { listPointer in
            buffer.withUnsafeMutableBytes { ask(fd, UnsafeMutableRawPointer(listPointer), $0.baseAddress!, $0.count, 0) }
        }
        guard answered == 0, buffer[0] >= 56, buffer[2] & UInt32(ATTR_VOL_CAPABILITIES) != 0 else { return volumeRefusal(type) }
        let format = buffer[6 + Int(VOL_CAPABILITIES_FORMAT)], formatValid = buffer[10 + Int(VOL_CAPABILITIES_FORMAT)]
        let interfaces = buffer[6 + Int(VOL_CAPABILITIES_INTERFACES)], interfacesValid = buffer[10 + Int(VOL_CAPABILITIES_INTERFACES)]
        let persistent = UInt32(VOL_CAP_FMT_PERSISTENTOBJECTIDS), exclusive = UInt32(VOL_CAP_INT_RENAME_EXCL)
        guard formatValid & persistent != 0, format & persistent != 0,
              interfacesValid & exclusive != 0, interfaces & exclusive != 0 else { return volumeRefusal(type) }
        // AS-051/AS-052: a volume that does not say which volume it is cannot be told from another disk put in its place.
        let bytes = buffer.withUnsafeBytes { Array($0) }
        guard answer(answered, bytes, uuidAt: 56) != nil else { return volumeRefusal(type) }
        return nil
    }

    /// The format only words the sentence; the refusal itself is decided by what the volume says it can do.
    private static func volumeRefusal(_ type: String?) -> String {
        switch type?.lowercased() {
        case "exfat": return "This disk is formatted as exFAT, which SquaredAway Files cannot check safely yet, so nothing was changed on it."
        case "msdos": return "This disk is formatted as FAT, which SquaredAway Files cannot check safely yet, so nothing was changed on it."
        case "smbfs", "nfs", "afpfs", "webdav":
            return "This is a network disk, which SquaredAway Files cannot check safely yet, so nothing was changed on it."
        default:
            return "This disk does not keep each item's identity, or cannot rename without replacing, or does not say which disk it is, so SquaredAway Files cannot check changes on it safely yet; nothing was changed on it."
        }
    }

    /// SR-B5, the last line of defence: every name handed to a syscall relative to a folder handle must
    /// be exactly one component. Callers already guarantee this; this layer does not trust them (SEC-046).
    static func requireOneComponent(_ name: String) throws {
        let bytes = Array(name.utf8)
        guard !bytes.isEmpty, bytes != [0x2E], bytes != [0x2E, 0x2E], !bytes.contains(0x2F), !bytes.contains(0) else {
            throw Failure("\(name.debugDescription) is not a single file name; nothing was changed.")
        }
    }

    /// Opens the folder by its canonical spelling with O_NOFOLLOW_ANY: if any component became a link
    /// after the check, the kernel refuses (ELOOP) instead of following it (SR-B2).
    static func openFolder(_ path: String) throws -> Folder {
        let fd = open(Paths.canonicalFolder(path), O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw Failure("The folder \(path) cannot be opened: \(errnoText()).", code: errno) }
        return try Folder(fd: fd)
    }

    /// The deepest folder of `path` that exists (opened without following links) and the names below it that do not.
    static func nearestExistingFolder(_ path: String) throws -> (Folder, missing: [String]) {
        var existing = Paths.canonicalFolder(path)
        var missing: [String] = []
        var fd: Int32
        while true {
            fd = open(existing, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
            if fd >= 0 { break }
            guard errno == ENOENT, existing != "/" else {
                throw Failure("The folder \(existing) cannot be opened: \(errnoText()).")
            }
            missing.insert(Paths.lastComponent(existing), at: 0)
            existing = Paths.parent(existing)
        }
        return (try Folder(fd: fd), missing)
    }

    /// Where a missing folder `name` would land under `parentReal`, refused unless it may be created there.
    private static func creatableFolder(_ name: String, in parentReal: String, gate: SafetyGate) throws -> String {
        try requireOneComponent(name)
        let target = Paths.join(parentReal, name)
        guard gate.isGranted(canonical: target), !ProtectedPaths.isProtectedDestination(target) else {
            throw Failure("\(target) is outside the added folders or protected.")
        }
        return target
    }

    /// Read-only twin of the mover's folder creation: where `path` is, or would be created, after the same checks.
    /// Creates nothing. `folder` is nil when part of the path does not exist yet.
    /// `device` is the volume the folder is or would be on, and `existingReal` the deepest folder of it that
    /// exists now (where a missing folder would be created).
    static func resolveFolder(_ path: String, gate: SafetyGate) throws -> (realPath: String, folder: Folder?, device: Int64, existingReal: String) {
        let (existing, missing) = try nearestExistingFolder(path)
        var real = existing.realPath
        for name in missing { real = try creatableFolder(name, in: real, gate: gate) }
        return (real, missing.isEmpty ? existing : nil, existing.device, existing.realPath)
    }

    /// SEC-051: whether a place may be changed, as far as its flags and permissions tell. Read-only. What
    /// cannot be settled is refused; access lists, system protection and a disk that goes away are not
    /// seen in advance (a documented limit: undo checks again at the syscall and says why it skipped).
    enum Changeable {
        static let lockFlags = UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND)

        /// The item or folder at `path` (canonical) carries no lock or append-only flag.
        @discardableResult
        static func requireUnlocked(_ path: String, _ label: String) throws -> stat {
            var st = stat()
            guard lstat(path, &st) == 0 else { throw unsettled(label) }
            guard st.st_flags & lockFlags == 0 else { throw Failure("\(label) is locked, so it cannot be changed right now.") }
            return st
        }

        /// This process may write to `path` (for a folder: add or remove names in it). Also refuses a
        /// read-only volume.
        static func requireWritable(_ path: String, _ label: String) throws {
            guard faccessat(AT_FDCWD, path, W_OK, AT_EACCESS) != 0 else { return }
            switch errno {
            case EACCES, EPERM, EROFS: throw Failure("\(label) is read-only, so it cannot be changed right now.")
            default: throw unsettled(label)
            }
        }

        static func requireReadable(_ path: String, _ label: String) throws {
            guard faccessat(AT_FDCWD, path, R_OK, AT_EACCESS) != 0 else { return }
            throw errno == EACCES || errno == EPERM ? Failure("\(label) cannot be read, so it cannot be copied back right now.") : unsettled(label)
        }

        static func unsettled(_ label: String) -> Failure {
            Failure("Whether \(label) may be changed cannot be checked right now, so it is not promised.")
        }
    }

    /// The names inside the folder `name` of `parent`, read through a handle opened without following links,
    /// and a way to ask the identity of one of them; nil unless that folder is `expected` and readable.
    static func contents(of name: String, in parent: Folder, expected: FileIdentity) -> (names: [String], identity: (String) -> FileIdentity?)? {
        let fd = openat(parent.fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0, let folder = try? Folder(fd: fd), let now = identity(in: folder), now.isSameItem(expected) else { return nil }
        let listing = dup(folder.fd)
        guard listing >= 0, let dir = fdopendir(listing) else { if listing >= 0 { close(listing) }; return nil }
        defer { closedir(dir) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                if errno != 0 { return nil }   // a read error is never taken as the end of the folder
                break
            }
            let entryName = withUnsafePointer(to: &entry.pointee.d_name) {
                String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
            }
            if entryName != ".", entryName != ".." { names.append(entryName) }
        }
        return (names, { child in identity(in: folder, child) })
    }

    /// The names inside an already opened folder, read through that handle; nil if it cannot be read.
    static func names(inOpened folder: Folder) -> [String]? {
        let listing = dup(folder.fd)
        guard listing >= 0, let dir = fdopendir(listing) else { if listing >= 0 { close(listing) }; return nil }
        defer { closedir(dir) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                if errno != 0 { return nil }   // a read error is never taken as the end of the folder
                break
            }
            let entryName = withUnsafePointer(to: &entry.pointee.d_name) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }
            if entryName != ".", entryName != ".." { names.append(entryName) }
        }
        return names
    }

    /// AC9: the link `name` in `folder` PROVED EQUAL to the original link: both opened as links themselves
    /// (O_SYMLINK), never followed and without blocking, both required to be links before anything is read, the
    /// original required to be the expected source (volume+inode); then, on those same two descriptors, the link
    /// text and every extended attribute compared (com.apple.provenance excepted). The identity is the copy
    /// descriptor's. A link's creation returns no descriptor, so what is proved is equality, not who made it.
    /// Attributes (AS-053, astra and fable-review 19:00): the copy's user attributes must be EXACTLY the original's,
    /// both ways, every one with the same value and none extra; only com.apple.provenance and com.apple.quarantine,
    /// the system's own, are left out (userAttributes).
    static func linkIdentity(of name: String, in folder: Folder, sameAs original: UserFiles.Place,
                             expected: FileIdentity) throws -> FileIdentity {
        let flags = O_RDONLY | O_SYMLINK | O_NONBLOCK | O_CLOEXEC
        let copyFD = openat(folder.fd, name, flags)
        guard copyFD >= 0 else { throw Failure("The copied link could not be opened: \(errnoText()).") }
        defer { close(copyFD) }
        let originalFD = original.folder.map { openat($0.fd, original.name, flags) } ?? open(original.canonical, flags)
        guard originalFD >= 0 else { throw Failure("The original link could not be opened: \(errnoText()).") }
        defer { close(originalFD) }
        var a = stat(), b = stat()
        guard fstat(copyFD, &a) == 0, a.st_mode & S_IFMT == S_IFLNK,
              fstat(originalFD, &b) == 0, b.st_mode & S_IFMT == S_IFLNK,
              identity(ofOpened: originalFD)?.isSameItem(expected) == true,
              let copied = linkBytes(copyFD), let source = linkBytes(originalFD), copied == source,
              let gained = userAttributes(copyFD), let carried = userAttributes(originalFD),
              carried.allSatisfy({ gained[$0.key] == $0.value }), gained.allSatisfy({ carried[$0.key] == $0.value }),
              let copy = identity(ofOpened: copyFD), copy.isSymlink else {
            throw Failure("The copy of the link is not proved equal to the original link, so it was left alone.")
        }
        return copy
    }

    /// X2: a link's target exactly as the bytes freadlink returned, never as a String (String == treats different
    /// compositions of the same letters as equal and turns every invalid byte into the same replacement).
    static func linkBytes(_ fd: Int32) -> [UInt8]? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
        let n = freadlink(fd, &buffer, buffer.count - 1)
        guard n >= 0 else { return nil }
        return buffer[0..<n].map { UInt8(bitPattern: $0) }
    }

    /// The identity of what a descriptor holds, its inode and its volume's UUID both read through that descriptor.
    static func identity(ofOpened fd: Int32) -> FileIdentity? {
        var st = stat()
        guard fstat(fd, &st) == 0 else { return nil }
        let type = st.st_mode & S_IFMT
        return FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino), isDirectory: type == S_IFDIR, isSymlink: type == S_IFLNK,
                            volume: volumeUUID(fd: fd))
    }

    /// The names inside an opened folder, read from its start through a copy of the descriptor; nil if unreadable.
    static func listNames(_ fd: Int32) -> [String]? {
        let listing = dup(fd)
        guard listing >= 0, let dir = fdopendir(listing) else { if listing >= 0 { close(listing) }; return nil }
        defer { closedir(dir) }
        rewinddir(dir)   // the copy shares the offset: always read from the first entry
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                if errno != 0 { return nil }   // a read error is never taken as the end of the folder
                break
            }
            let entryName = withUnsafePointer(to: &entry.pointee.d_name) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }
            if entryName != ".", entryName != ".." { names.append(entryName) }
        }
        return names
    }

    /// The attributes an item carries that are not the system's own: what a user or another app put on it.
    /// com.apple.provenance (excepted by xattrs) and com.apple.quarantine, which the system may put on whatever a
    /// sandboxed app writes, are not anyone's data. nil if they cannot be read: then nothing is accounted for.
    static func userAttributes(_ fd: Int32) -> [String: Data]? {
        xattrs(fd: fd)?.filter { $0.key != "com.apple.quarantine" }
    }

    /// Extended attributes read through a descriptor (com.apple.provenance excepted, as in sameTree). nil if they
    /// cannot be read in full; a volume without extended attributes has none.
    static func xattrs(fd: Int32) -> [String: Data]? {
        let size = flistxattr(fd, nil, 0, 0)
        if size < 0 { return errno == ENOTSUP ? [:] : nil }
        guard size > 0 else { return [:] }
        var names = [CChar](repeating: 0, count: size)
        guard flistxattr(fd, &names, size, 0) == size else { return nil }
        var result: [String: Data] = [:]
        for name in String(decoding: names.map { UInt8(bitPattern: $0) }, as: UTF8.self).split(separator: "\0") {
            let key = String(name)
            if key == "com.apple.provenance" { continue }
            let n = fgetxattr(fd, key, nil, 0, 0, 0)
            guard n >= 0 else { return nil }
            var data = Data(count: n)
            let read = data.withUnsafeMutableBytes { fgetxattr(fd, key, $0.baseAddress, n, 0, 0) }
            guard read == n else { return nil }
            result[key] = data
        }
        return result
    }

    /// AC8 (narrowed): an item the engine copied is PROVED EQUAL to its source, all the way down, or it is not
    /// accounted for: same type; no extended attribute but the system's own that the source item does not carry
    /// with the same value (one it lacks is allowed: a copy cut short); a link with the same text; a file no longer than the source's and byte-
    /// equal to its beginning (a copy cut short is a prefix); a folder whose every entry is, by the same rule, the
    /// same-named entry of the source. Read only through descriptors opened without following and without
    /// blocking, the type checked before any read. Nothing here proves who made an item, only that losing it loses
    /// nothing the source does not still hold.
    static func provedCopy(_ candidate: Int32, of source: Int32, depth: Int = 0) -> Bool {
        guard depth < 256 else { return false }
        var a = stat(), b = stat()
        guard fstat(candidate, &a) == 0, fstat(source, &b) == 0, a.st_mode & S_IFMT == b.st_mode & S_IFMT else { return false }
        guard let theirs = xattrs(fd: source), let own = userAttributes(candidate),
              own.allSatisfy({ theirs[$0.key] == $0.value }) else { return false }
        switch a.st_mode & S_IFMT {
        case S_IFLNK:
            guard let x = linkBytes(candidate), let y = linkBytes(source) else { return false }
            return x == y
        case S_IFREG:
            guard a.st_size <= b.st_size else { return false }
            var offset: off_t = 0
            var left = [UInt8](repeating: 0, count: 1 << 20), right = [UInt8](repeating: 0, count: 1 << 20)
            while offset < a.st_size {
                let want = Int(min(off_t(left.count), a.st_size - offset))
                let n = left.withUnsafeMutableBytes { pread(candidate, $0.baseAddress, want, offset) }
                let m = right.withUnsafeMutableBytes { pread(source, $0.baseAddress, want, offset) }
                guard n == want, m == want, left[0..<n] == right[0..<n] else { return false }
                offset += off_t(n)
            }
            return true
        case S_IFDIR:
            guard let names = listNames(candidate) else { return false }
            for name in names {
                guard let c = openChild(candidate, name) else { return false }
                defer { close(c) }
                guard let s = openChild(source, name) else { return false }
                defer { close(s) }
                guard provedCopy(c, of: s, depth: depth + 1) else { return false }
            }
            return true
        default:
            return false   // pipes, devices and sockets are never copied (SR-C7), so never accounted for
        }
    }

    /// `name` in the folder `dir`, opened as what lstat says it is (folder, link itself, or file), never
    /// followed and without blocking, and the same object as that lstat; nil for anything else.
    static func openChild(_ dir: Int32, _ name: String) -> Int32? {
        guard (try? requireOneComponent(name)) != nil else { return nil }
        var st = stat()
        guard fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
        let flags: Int32
        switch st.st_mode & S_IFMT {
        case S_IFDIR: flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        case S_IFLNK: flags = O_RDONLY | O_SYMLINK | O_NONBLOCK | O_CLOEXEC
        case S_IFREG: flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        default: return nil
        }
        let fd = openat(dir, name, flags)
        guard fd >= 0 else { return nil }
        var now = stat()
        guard fstat(fd, &now) == 0, now.st_dev == st.st_dev, now.st_ino == st.st_ino else { close(fd); return nil }
        return fd
    }

    /// `name` in `folder`, through the folder's handle: the inode from fstatat on that handle, the volume the handle's
    /// own, and only when the item is on the handle's volume (its device number is the handle's; otherwise it is the
    /// top of another volume mounted there and carries none).
    static func identity(in folder: Folder, _ name: String) -> FileIdentity? {
        guard (try? requireOneComponent(name)) != nil else { return nil }
        var st = stat()
        guard fstatat(folder.fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
        let type = st.st_mode & S_IFMT
        return FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino),
                            isDirectory: type == S_IFDIR, isSymlink: type == S_IFLNK,
                            volume: Int64(st.st_dev) == folder.device ? folder.volume : nil)
    }

    static func identity(in folder: Folder) -> FileIdentity? {
        var st = stat()
        guard fstat(folder.fd, &st) == 0, Int64(st.st_dev) == folder.device else { return nil }
        return FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino), isDirectory: true, isSymlink: false, volume: folder.volume)
    }

    /// Same-volume move. The kernel refuses atomically if anything exists at the destination.
    static func renameExclusive(_ from: Folder, _ fromName: String, _ to: Folder, _ toName: String) throws {
        try requireOneComponent(fromName)
        try requireOneComponent(toName)
        // RENAME_RESOLVE_BENEATH makes the kernel refuse any resolution that leaves the folders. A macOS
        // that does not know the flag answers EINVAL without changing anything, so it is retried without.
        let base = UInt32(RENAME_EXCL) | UInt32(RENAME_NOFOLLOW_ANY)
        var rc = renameatx_np(from.fd, fromName, to.fd, toName, base | UInt32(RENAME_RESOLVE_BENEATH))
        if rc != 0, errno == EINVAL { rc = renameatx_np(from.fd, fromName, to.fd, toName, base) }
        guard rc == 0 else {
            if errno == EEXIST { throw Failure("\(Paths.join(to.realPath, toName)) already exists, and nothing is ever overwritten.") }
            throw Failure("Moving \(fromName) failed: \(errnoText()).")
        }
    }

    /// Same, from an absolute path, for a source folder this process may not open (the Trash, which
    /// privacy protection keeps unlistable) but may rename out of.
    static func renameExclusive(path from: String, _ to: Folder, _ toName: String) throws {
        try requireOneComponent(toName)
        guard renameatx_np(AT_FDCWD, Paths.canonicalItem(from), to.fd, toName,
                           UInt32(RENAME_EXCL) | UInt32(RENAME_NOFOLLOW_ANY)) == 0 else {
            if errno == EEXIST { throw Failure("\(Paths.join(to.realPath, toName)) already exists, and nothing is ever overwritten.") }
            throw Failure("Moving \(from) failed: \(errnoText()).")
        }
    }

    /// Moves an item to the Trash and returns where it went.
    /// Runs once per item, so Foundation's autoreleased objects are drained here, not when the thread idles.
    static func trash(_ path: String) throws -> String? {
        try autoreleasepool {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
            return resulting?.path
        }
    }

    /// Cross-volume copy (SR-C5): copyfile with EXCL and NOFOLLOW into a new hidden name, every copied
    /// file flushed to the device with F_FULLFSYNC, then compared with the original (type, size, bytes,
    /// extended attributes, link text). Only a copy that is on the disk and identical is trusted.
    static func copyVerified(from source: String, to destination: String) throws {
        try copyWhole(source, destination)
        try flushTree(destination)
        guard try sameTree(source, destination) else { throw Failure("The copy of \(source) does not match the original.") }
    }

    /// One item copied whole (a folder with everything in it), never replacing anything, never following a link.
    private static func copyWhole(_ source: String, _ destination: String) throws {
        var st = stat()
        guard lstat(source, &st) == 0 else { throw Failure("\(source) is gone.") }
        var flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_EXCL | COPYFILE_NOFOLLOW)
        if st.st_mode & S_IFMT == S_IFDIR { flags |= copyfile_flags_t(COPYFILE_RECURSIVE) }
        guard copyfile(source, destination, nil, flags) == 0 else { throw Failure("Copying \(source) failed: \(errnoText()).") }
    }

    /// Data (for a file) and attributes copied descriptor to descriptor.
    private static func copyThrough(_ source: Int32, _ destination: Int32, _ label: String) throws {
        guard fcopyfile(source, destination, nil, copyfile_flags_t(COPYFILE_ALL)) == 0 else {
            throw Failure("Copying \(label) failed: \(errnoText()).")
        }
    }

    /// SEC-054: a folder copied into the empty folder `target` that the engine made (and journaled) first, so a
    /// half-copied tree is provably the engine's own: each item inside is copied whole into it, then the folder's
    /// own attributes, then everything is flushed and compared like any copy.
    static func copyFolderVerified(from place: UserFiles.Place, expected: FileIdentity, into folder: Folder, _ name: String,
                                   target: FileIdentity) throws {
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        let source = place.folder.map { openat($0.fd, place.name, flags) } ?? open(place.canonical, flags)
        guard source >= 0 else { throw Failure("\(place.canonical) could not be opened for the copy: \(errnoText()).") }
        defer { close(source) }
        let destination = openat(folder.fd, name, flags)
        guard destination >= 0 else { throw Failure("The folder for the copy could not be opened: \(errnoText()).") }
        defer { close(destination) }
        var a = stat(), b = stat()
        guard fstat(source, &a) == 0, identity(ofOpened: source)?.isSameItem(expected) == true, a.st_mode & S_IFMT == S_IFDIR,
              fstat(destination, &b) == 0, identity(ofOpened: destination)?.isSameItem(target) == true, b.st_mode & S_IFMT == S_IFDIR else {
            throw Failure("The original or the folder for its copy changed before the copy; nothing was copied.")
        }
        let copied = Paths.join(folder.realPath, name)
        let listing = dup(source)
        guard listing >= 0, let dir = fdopendir(listing) else { if listing >= 0 { close(listing) }; throw Failure("\(place.canonical) could not be read.") }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                if errno != 0 { closedir(dir); throw Failure("\(place.canonical) could not be read to the end.") }
                break
            }
            let entryName = withUnsafePointer(to: &entry.pointee.d_name) { String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self)) }
            if entryName != ".", entryName != ".." { names.append(entryName) }
        }
        closedir(dir)
        for item in names {
            try requireOneComponent(item)
            try copyWhole(Paths.join(place.canonical, item), Paths.join(copied, item))
        }
        try copyThrough(source, destination, place.canonical)   // the folder's own attributes, after its contents
        try flushTree(copied)
        guard try sameTree(place.canonical, copied) else { throw Failure("The copy of \(place.canonical) does not match the original.") }
    }

    /// A regular file copied into the empty file `target` that the engine made in `folder` (so its identity was
    /// known, and journaled, before any byte was written): both ends opened without following links and proved
    /// by identity, data and attributes copied fd to fd, flushed to the device, then compared like any copy.
    static func copyFileVerified(from place: UserFiles.Place, expected: FileIdentity, into folder: Folder, _ name: String,
                                 target: FileIdentity) throws {
        // O_NONBLOCK: a pipe or device put at either name after the proof cannot make an open wait under the lease
        // (remark a); then both ends must be regular files of the proven identities.
        let source = place.folder.map { openat($0.fd, place.name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
            ?? open(place.canonical, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard source >= 0 else { throw Failure("\(place.canonical) could not be opened for the copy: \(errnoText()).") }
        defer { close(source) }
        let destination = openat(folder.fd, name, O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard destination >= 0 else { throw Failure("The file for the copy could not be opened: \(errnoText()).") }
        defer { close(destination) }
        var a = stat(), b = stat()
        guard fstat(source, &a) == 0, identity(ofOpened: source)?.isSameItem(expected) == true, a.st_mode & S_IFMT == S_IFREG,
              fstat(destination, &b) == 0, identity(ofOpened: destination)?.isSameItem(target) == true, b.st_mode & S_IFMT == S_IFREG else {
            throw Failure("The original or the file for its copy changed before the copy; nothing was copied.")
        }
        try copyThrough(source, destination, place.canonical)
        guard fcntl(destination, F_FULLFSYNC) == 0 else { throw Failure("The copy could not be flushed to the disk: \(errnoText()).") }
        let copied = Paths.join(folder.realPath, name)
        guard try sameTree(place.canonical, copied) else { throw Failure("The copy of \(place.canonical) does not match the original.") }
    }

    /// F_FULLFSYNC on every regular file and folder of the copy: fsync alone leaves data in the drive cache.
    private static func flushTree(_ root: String) throws {
        try FTSWalk.run(root) { _, entry, info, _ in
            guard info == FTS_F || info == FTS_DP, let p = entry.pointee.fts_path else { return }
            let fd = open(p, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw Failure("The copy could not be flushed: \(errnoText()).") }
            defer { close(fd) }
            guard fcntl(fd, F_FULLFSYNC) == 0 else { throw Failure("The copy could not be flushed to the disk: \(errnoText()).") }
        }
    }

    private static func sameTree(_ a: String, _ b: String) throws -> Bool {
        var sa = stat(), sb = stat()
        guard lstat(a, &sa) == 0, lstat(b, &sb) == 0, sa.st_mode & S_IFMT == sb.st_mode & S_IFMT else { return false }
        // fable-review 19:06 (E): both ways. The copy is the engine's own (AC7, AC8), so a user attribute on it that the
        // original lacks is something someone else put there; only the system's own (provenance, quarantine) differ.
        let copied = xattrs(b).filter { $0.key != "com.apple.quarantine" }, original = xattrs(a).filter { $0.key != "com.apple.quarantine" }
        guard copied == original else { return false }
        switch sa.st_mode & S_IFMT {
        case S_IFLNK:
            return (try? FileManager.default.destinationOfSymbolicLink(atPath: a)) ==
                (try? FileManager.default.destinationOfSymbolicLink(atPath: b))
        case S_IFREG:
            guard sa.st_size == sb.st_size else { return false }
            return try sameBytes(a, b)
        case S_IFDIR:
            let fm = FileManager.default
            let left = try fm.contentsOfDirectory(atPath: a).sorted(), right = try fm.contentsOfDirectory(atPath: b).sorted()
            guard left == right else { return false }
            for name in left {
                if try !sameTree(Paths.join(a, name), Paths.join(b, name)) { return false }
            }
            return true
        default:
            return false   // pipes, devices and sockets are never copied (SR-C7)
        }
    }

    /// Extended attributes by name, without following links; com.apple.provenance is per-file system state, not user
    /// data (sameTree also leaves out com.apple.quarantine, which the system may put on what a sandboxed app writes).
    private static func xattrs(_ path: String) -> [String: Data] {
        let size = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        guard size > 0 else { return [:] }
        var names = [CChar](repeating: 0, count: size)
        guard listxattr(path, &names, size, XATTR_NOFOLLOW) == size else { return [:] }
        var result: [String: Data] = [:]
        for name in String(decoding: names.map { UInt8(bitPattern: $0) }, as: UTF8.self).split(separator: "\0") {
            let key = String(name)
            if key == "com.apple.provenance" { continue }
            let n = getxattr(path, key, nil, 0, 0, XATTR_NOFOLLOW)
            guard n >= 0 else { continue }
            var data = Data(count: n)
            _ = data.withUnsafeMutableBytes { getxattr(path, key, $0.baseAddress, n, 0, XATTR_NOFOLLOW) }
            result[key] = data
        }
        return result
    }

    private static func sameBytes(_ a: String, _ b: String) throws -> Bool {
        guard let ha = FileHandle(forReadingAtPath: a), let hb = FileHandle(forReadingAtPath: b) else { return false }
        defer { try? ha.close(); try? hb.close() }
        while true {
            let ca = try ha.read(upToCount: 1 << 20) ?? Data(), cb = try hb.read(upToCount: 1 << 20) ?? Data()
            if ca != cb { return false }
            if ca.isEmpty { return true }
        }
    }
}

extension FileIdentity {
    /// AS-051/AS-052: the same item is the same inode on the same VOLUME, by the volume's UUID; the device number is
    /// not compared (the same disk plugged in again gets another one, and another disk can get this one). An identity
    /// without a volume (an older record, a volume that reports none) is the same as nothing, not even itself.
    /// Two exact block copies of one disk share the UUID and the inodes; this cannot tell them apart (named limit).
    func isSameItem(_ other: FileIdentity) -> Bool {
        guard let mine = volume, let theirs = other.volume else { return false }
        return mine == theirs && inode == other.inode
    }
}

/// One move, used by apply and by undo. Re-checks everything against the open folders right before
/// the rename and reports each stage to the log through the hooks before it happens.
struct Mover {
    let gate: SafetyGate
    /// Identifies the run and entry in temporary names, so recovery can recognize them.
    var tempTag: String = String(UUID().uuidString.prefix(8))
    var onCreatedFolder: (String, FileIdentity) async throws -> Void = { _, _ in }
    var onStart: (_ tempPath: String?, _ crossVolume: Bool) async throws -> Void = { _, _ in }
    var onCopied: (_ copy: FileIdentity) async throws -> Void = { _ in }
    /// F2: the identity of the empty file a regular file is copied into, journaled before any byte is written.
    var onCopyTarget: (_ target: FileIdentity) async throws -> Void = { _ in }
    /// SEC-053: the identity of the engine's own folder for a cross-volume copy, before any byte goes into it.
    var onTempCreated: (_ folder: FileIdentity) async throws -> Void = { _ in }
    var onSourceTrashed: (_ trashPath: String) async throws -> Void = { _ in }
    /// Current grants, read again after every journal write (the write can block while a folder is removed).
    var currentGrants: (@Sendable () async -> [URL])?
    /// AS-052 (undo, plan (g)): the volume the item must go back onto, by its UUID: the one the journal says it came
    /// from. The folder it goes into is asked before anything is made, and its handle again once it is open; another
    /// disk at the same place is refused. nil: no such requirement (apply).
    var requiredVolume: UUID?

    /// Where a move may take its source from. Every move checks it (SEC-048: undo once did not, so a
    /// forged journal entry could pull an outside file into a root).
    enum SourceRule: Sendable {
        /// Inside a granted root and not protected: apply, and undo of a move or rename.
        case granted
        /// Directly inside the Trash folder of the item's own volume: undo putting a trashed item back.
        case trash
    }

    /// `expected` is the identity the caller verified; `source` says where the source may be (undo's
    /// source may sit in the Trash and is vouched for by its recorded identity instead.
    /// The item sits at the top level of the Trash folder of its own volume (canonical, byte-wise).
    /// The volume is taken from the parent folder, so the item itself is never looked at (SEC-050).
    static func isDirectlyInTrash(_ canonicalPath: String) -> Bool {
        autoreleasepool {
            guard let trash = try? FileManager.default.url(for: .trashDirectory, in: .userDomainMask,
                                                           appropriateFor: URL(fileURLWithPath: Paths.parent(canonicalPath)), create: false)
            else { return false }
            return Paths.sameKey(Paths.parent(canonicalPath), Paths.canonicalFolder(trash.path))
        }
    }

    /// The source as `move` sees it, after the checks it makes before changing anything.
    private struct Source {
        let folder: FileOps.Folder?   // nil for the Trash, which can be renamed out of but not opened
        let name: String
        let real: String
        let identity: FileIdentity
        let witness: FileOps.Folder?   // held on the item's volume when its own folder cannot be opened (the Trash)
    }

    private func checkedSource(_ from: String, expected: FileIdentity, rule: SourceRule, witness: FileOps.Folder?) throws -> Source {
        let srcName = Paths.lastComponent(from)
        var srcFolder: FileOps.Folder?
        do { srcFolder = try FileOps.openFolder(Paths.parent(from)) }
        catch let e as FileOps.Failure where rule == .trash && (e.code == EPERM || e.code == EACCES) { srcFolder = nil }
        let srcReal = srcFolder.map { Paths.join($0.realPath, srcName) } ?? Paths.canonicalItem(from)
        // A Trash folder this process may not open: the item is asked through a folder held on its volume (the one it
        // goes back into), so its inode and its volume's UUID still belong together.
        let found = srcFolder.map { FileOps.identity(in: $0, srcName) } ?? FileIdentity.of(from, witness: witness)
        guard let current = found, current.isSameItem(expected) else {
            throw FileOps.Failure("The item at \(from) is not the one that was expected; it was left alone.")
        }
        switch rule {
        case .granted:
            guard gate.isGranted(canonical: srcReal), !ProtectedPaths.isProtectedItem(srcReal) else {
                throw FileOps.Failure("\(from) is outside the added folders or protected; it was left alone.")
            }
        case .trash:
            guard Mover.isDirectlyInTrash(srcReal) else {
                throw FileOps.Failure("\(from) is not in the Trash; it was left alone.")
            }
        }
        return Source(folder: srcFolder, name: srcName, real: srcReal, identity: current, witness: witness)
    }

    /// Plan (g): the folder an undo puts an item back into must be on the volume the item came from.
    private func checkRequiredVolume(_ folder: FileOps.Folder) throws {
        guard let requiredVolume else { return }
        guard folder.volume == requiredVolume else {
            throw FileOps.Failure("The disk at \(folder.realPath) is not the one this item came from, so it was not put back there.")
        }
    }

    private func checkDestination(_ to: String, real dstReal: String, source: Source) throws {
        guard gate.isGranted(canonical: dstReal), !ProtectedPaths.isProtectedDestination(dstReal) else {
            throw FileOps.Failure("\(to) is outside the added folders or protected.")
        }
        if source.identity.isDirectory, Paths.isInside(dstReal, source.real) {
            throw FileOps.Failure("A folder cannot be moved into itself.")
        }
    }

    /// An item already at the destination is refused unless it is the source itself under another spelling.
    private func checkOccupant(_ existing: FileIdentity, at to: String, real dstReal: String, source: Source) throws {
        guard existing.isSameItem(source.identity), Paths.sameKey(source.real, dstReal) else {
            throw FileOps.Failure("\(to) already exists, and nothing is ever overwritten.")
        }
        if !Paths.sameBytes(source.real, dstReal), source.folder == nil {
            throw FileOps.Failure("\(to) already exists, and nothing is ever overwritten.")
        }
    }

    /// Read-only: every check `move` makes before it changes anything, with the same reasons, creating no
    /// folder. Undo runs it before acting and the undo preview runs it alone, so both give the same answer
    /// at the same moment (S17.1a). `move` still checks again at the syscall.
    /// Returns true when the move would be a rename on one volume (the item keeps its identity), false when
    /// it would be a verified copy to another volume.
    @discardableResult
    func preflight(from: String, to: String, expected: FileIdentity, source rule: SourceRule) throws -> Bool {
        let from = Paths.standardized(from), to = Paths.standardized(to)
        let (nearest, _) = try FileOps.nearestExistingFolder(Paths.parent(to))
        try checkRequiredVolume(nearest)
        let source = try checkedSource(from, expected: expected, rule: rule, witness: nearest)
        let (parentReal, parent, device, existingReal) = try FileOps.resolveFolder(Paths.parent(to), gate: gate)
        if let refusal = FileOps.uncheckableVolume(atPath: Paths.parent(source.real)) ?? FileOps.uncheckableVolume(atPath: existingReal) {   // X5: the item's folder
            throw FileOps.Failure(refusal)
        }
        let dstName = Paths.lastComponent(to)
        let dstReal = Paths.join(parentReal, dstName)
        try checkDestination(to, real: dstReal, source: source)
        if let parent, let existing = FileOps.identity(in: parent, dstName) {
            try checkOccupant(existing, at: to, real: dstReal, source: source)
        }
        let sameVolume = device == source.identity.device
        try checkChangeable(source, rule: rule, intoFolder: existingReal, sameVolume: sameVolume)
        return sameVolume
    }

    /// SEC-051: the flags and permissions a move needs. The item and the folder it leaves must carry no lock
    /// or append-only flag and the folder must be writable; so must the folder it goes into (or, when that
    /// is still to be created, the folder it would be created in). A folder that changes parent also needs
    /// write access to itself; a copy to another volume needs read access to the item.
    /// The Trash folder itself is never asked (chief 08:25): inside the app sandbox it may not answer as the
    /// system would act, so a restore out of the Trash is checked only for a lock on the item, and if the
    /// system then refuses the move, undo skips it and says why.
    private func checkChangeable(_ source: Source, rule: SourceRule, intoFolder target: String, sameVolume: Bool) throws {
        let st = try FileOps.Changeable.requireUnlocked(source.real, source.name)
        let leaving = Paths.parent(source.real)
        if rule == .granted {
            let leavingStat = try FileOps.Changeable.requireUnlocked(leaving, "The folder \(leaving)")
            try FileOps.Changeable.requireWritable(leaving, "The folder \(leaving)")
            // In a folder with the sticky bit only the owner of an item (or of the folder) may move it.
            if leavingStat.st_mode & S_ISVTX != 0, st.st_uid != geteuid(), leavingStat.st_uid != geteuid() {
                throw FileOps.Failure("The folder \(leaving) is read-only, so it cannot be changed right now.")
            }
        }
        if !Paths.sameBytes(target, leaving) {
            try FileOps.Changeable.requireUnlocked(target, "The folder \(target)")
            try FileOps.Changeable.requireWritable(target, "The folder \(target)")
            // Not asked of a folder still in the Trash either: only its lock flags are (see above).
            if source.identity.isDirectory, rule == .granted { try FileOps.Changeable.requireWritable(source.real, source.name) }
        }
        // A link is copied as its text, which needs no read access to anything it may point at (AS-029).
        if !sameVolume, !source.identity.isSymlink { try FileOps.Changeable.requireReadable(source.real, source.name) }
    }

    @discardableResult
    func move(from: String, to: String, expected: FileIdentity, source rule: SourceRule) async throws -> String? {
        try await moveProving(from: from, to: to, expected: expected, source: rule).note
    }

    /// AC4/S1: the same move, also returning the identity of the object the choke point proved it put at `to`
    /// (the moved item itself for a rename, the published copy for another volume), so a caller records THAT
    /// and never whatever happens to be at the destination later.
    func moveProving(from: String, to: String, expected: FileIdentity, source rule: SourceRule) async throws -> (note: String?, placed: FileIdentity) {
        let from = Paths.standardized(from), to = Paths.standardized(to)
        let (nearest, _) = try FileOps.nearestExistingFolder(Paths.parent(to))
        try checkRequiredVolume(nearest)
        let source = try checkedSource(from, expected: expected, rule: rule, witness: nearest)
        let srcFolder = source.folder, srcName = source.name, srcReal = source.real, current = source.identity
        // Every change below goes through UserFiles, which reads the grants itself at the moment of the change
        // and re-proves the objects as its last step (chief 09:55). A mover made without a provider (tests)
        // uses the folders it was made with.
        let fixed = gate.grants.map { URL(fileURLWithPath: $0) }
        let grants: UserFiles.Grants = currentGrants ?? { fixed }
        let containment: UserFiles.Containment = rule == .granted ? .added : .trash
        let sourcePlace = srcFolder.map { UserFiles.Place(in: $0, srcName) } ?? UserFiles.Place(inTrash: srcReal, witness: nearest)

        // AS-048/X4: a volume the engine cannot check, where the item is or where it goes, is refused before
        // anything is made or changed (no destination folder, no copy folder).
        if let refusal = srcFolder.map({ FileOps.uncheckableVolume(fd: $0.fd) }) ?? FileOps.uncheckableVolume(atPath: Paths.parent(srcReal)) {   // X5
            throw FileOps.Failure(refusal)
        }
        if let refusal = FileOps.uncheckableVolume(fd: nearest.fd) { throw FileOps.Failure(refusal) }
        let dstFolder = try await openOrCreateFolder(Paths.parent(to), grants: grants)
        if let refusal = FileOps.uncheckableVolume(fd: dstFolder.fd) { throw FileOps.Failure(refusal) }
        try checkRequiredVolume(dstFolder)   // again on the handle the change goes through, after the awaits
        let dstName = Paths.lastComponent(to)
        let dstReal = Paths.join(dstFolder.realPath, dstName)
        try checkDestination(to, real: dstReal, source: source)

        if let existing = FileOps.identity(in: dstFolder, dstName) {
            try checkOccupant(existing, at: to, real: dstReal, source: source)
            if Paths.sameBytes(srcReal, dstReal) { return (nil, current) }
            guard let srcFolder else { throw FileOps.Failure("\(to) already exists, and nothing is ever overwritten.") }
            // Same file under another case or normalization: two steps through a temporary name.
            let temp = ".squaredaway-case-\(tempTag)"
            try await onStart(Paths.join(srcFolder.realPath, temp), false)
            try await UserFiles.renameThroughTemporary(sourcePlace, expected: current, from: containment, temp: temp,
                                                       into: dstFolder, name: dstName, grants: grants)
            return (nil, current)
        }

        if dstFolder.device == current.device {
            try await onStart(nil, false)
            try await UserFiles.rename(sourcePlace, expected: current, from: containment, into: dstFolder, name: dstName, grants: grants)
            return (nil, current)
        }

        // Another volume: copy into a hidden folder of our own, verify, give the copy its place, then Trash the
        // original. The folder's identity is journaled before any byte is copied into it, so recovery can prove
        // that a leftover is ours (SEC-053).
        let temp = ".squaredaway-partial-\(tempTag)"
        try await onStart(Paths.join(dstFolder.realPath, temp), true)
        let (boxFolder, box) = try await UserFiles.makeFolder(temp, in: dstFolder, mode: 0o700, grants: grants)
        /// Our own folder goes to the Trash only while it is still the folder we made AND holds nothing but what
        /// `contents` allows (AS-030): a folder holding anything else is left where it is, and the step says so.
        func discardBox(_ contents: UserFiles.Contents = .nothingBut([])) async -> String {
            do { try await UserFiles.trash(.init(in: dstFolder, temp), expected: box, contents: contents, grants: grants); return "" }
            catch { return " The folder for the copy was left at \(Paths.join(dstFolder.realPath, temp)) (\(error.localizedDescription))." }
        }
        /// What the copy folder may hold when it goes to the Trash (AC8, narrowed): the engine's own file (identity
        /// from its O_EXCL descriptor), or a folder or link child only if PROVED EQUAL to this step's source, decided
        /// inside the Trash action after its grants read.
        func ownCopy(_ child: FileIdentity) -> UserFiles.Contents {
            child.isDirectory || child.isSymlink
                ? .atMostCopyOf(name: dstName, identity: child, source: srcReal, original: current, sourceIn: containment)
                : .atMost(name: dstName, identity: child)
        }
        func failed(_ error: Error, discarding contents: UserFiles.Contents = .nothingBut([])) async -> Error {
            let note = await discardBox(contents)
            // A journal failure keeps its type, so the applier stops the run as needsRecovery (remark e); the copy
            // folder stays journaled, so recovery names or removes it.
            if let journal = error as? SquaredAwayError, case .operationLog = journal { return error }
            return note.isEmpty ? error : FileOps.Failure(error.localizedDescription + note)
        }
        do { try await onTempCreated(box) } catch { throw await failed(error) }
        // A regular file is copied into an empty file made first, whose identity is journaled before any byte is
        // written (onCopyTarget), so recovery can prove even a half-written copy is ours (F2). Every copy is
        // journaled again once verified (onCopied).
        var target: FileIdentity?
        if !current.isSymlink {
            do {
                // SEC-054: a folder's top is made first too, so a half-copied tree is provably ours.
                let made = current.isDirectory
                    ? try await UserFiles.makeFolder(dstName, in: boxFolder, mode: 0o700, grants: grants).1
                    : try await UserFiles.makeFile(dstName, in: boxFolder, grants: grants)
                target = made
                try await onCopyTarget(made)
            } catch { throw await failed(error, discarding: target.map { ownCopy($0) } ?? .nothingBut([])) }
        }
        // AC1: the copy is an action like any other: grants read afresh, source and folder re-proved, inside UserFiles.
        let copy: FileIdentity
        do {
            copy = try await UserFiles.copy(sourcePlace, expected: current, from: containment, into: boxFolder,
                                            folderIdentity: box, name: dstName, target: target, grants: grants)
        } catch { throw await failed(error, discarding: target.map { ownCopy($0) } ?? .nothingBut([])) }
        try await onCopied(copy)
        // The copy gets its name only if it is still the verified copy, inside our folder, in place (AS-030).
        do {
            try await UserFiles.rename(.init(in: boxFolder, dstName), expected: copy, from: .added,
                                       into: dstFolder, name: dstName, grants: grants)
        } catch { throw await failed(error, discarding: ownCopy(copy)) }
        // Now empty; it goes to the Trash like everything else (nothing is ever deleted). If it cannot, the step's
        // message names it (F5); it stays journaled, so recovery can find it.
        let leftover = await discardBox()
        let trashed: String?
        do { trashed = try await UserFiles.trash(sourcePlace, expected: current, from: containment, grants: grants) }
        catch { return ("Copied and verified; the original was left at \(from) (\(error.localizedDescription))." + leftover, copy) }
        // Not inside the catch above: the original IS in the Trash now. If its location cannot be journaled
        // the error propagates and the run stops as needsRecovery, never "still at" the old place.
        if let trashed { try await onSourceTrashed(trashed) }
        return (leftover.isEmpty ? nil : String(leftover.dropFirst()), copy)
    }

    /// Opens `path`, creating each missing folder through the choke point (grants read at that moment).
    private func openOrCreateFolder(_ path: String, grants: UserFiles.Grants) async throws -> FileOps.Folder {
        var (folder, missing) = try FileOps.nearestExistingFolder(path)
        for name in missing {
            let (made, identity) = try await UserFiles.makeFolder(name, in: folder, grants: grants)
            try await onCreatedFolder(made.realPath, identity)
            folder = made
        }
        return folder
    }
}
