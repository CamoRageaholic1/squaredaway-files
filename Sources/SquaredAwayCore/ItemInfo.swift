import Foundation
import Darwin

/// Everything the engine knows about one item, read in one pass from lstat plus prefetched resource
/// values. Reading this never opens the file, so it never triggers an iCloud download.
struct ItemInfo: Sendable {
    var path: String            // on-disk path (for an iCloud stub, the stub's path)
    var diskName: String        // name on disk
    var name: String            // name the user sees (an iCloud stub shows the real file's name)
    var kind: FileNode.Kind
    var size: Int64?            // regular files only
    var modified: Date?
    var created: Date?
    var tags: [String]
    var isPlaceholder: Bool
    var isHidden: Bool          // dot-name or the hidden flag, except iCloud stubs
    var isSpecial: Bool         // FIFO, device or socket: never opened
    var identity: FileIdentity
    var snapshot: FileSnapshot

    var url: URL { URL(fileURLWithPath: path, isDirectory: kind == .folder || kind == .package) }

    var node: FileNode {
        // Not standardizedFileURL: it silently drops a leading /private and so respells the path.
        FileNode(id: url, name: name, kind: kind, size: size, modified: modified,
                 tags: tags, isICloudPlaceholder: isPlaceholder)
    }

    /// Name split for templates and extension conditions. Folders have no extension.
    var stemAndExtension: (stem: String, ext: String) {
        guard kind != .folder else { return (name, "") }
        return ItemInfo.split(name)
    }

    static func split(_ name: String) -> (stem: String, ext: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex,
              name.index(after: dot) != name.endIndex else { return (name, "") }
        return (String(name[..<dot]), String(name[name.index(after: dot)...]))
    }
}

enum ItemReader {
    /// Extensions treated as packages without asking Launch Services, including ones it may not know on
    /// this Mac (an .xcodeproj without Xcode installed, for example).
    static let packageExtensions: Set<String> = [
        "app", "appex", "bundle", "framework", "plugin", "kext", "prefpane", "saver", "qlgenerator",
        "mdimporter", "component", "xpc", "systemextension", "dsym", "xcodeproj", "xcworkspace",
        "xcarchive", "playground", "docarchive", "photoslibrary", "photolibrary", "aplibrary",
        "musiclibrary", "tvlibrary", "imovielibrary", "theater", "fcpbundle", "logicx", "band",
        "pages", "numbers", "key", "rtfd", "scptd", "workflow", "action", "wdgt", "sparsebundle",
        "mpkg", "pkg", "mlpackage", "mlmodelc", "lpdf", "rcproject", "reality", "vst", "vst3", "aaxplugin",
    ]

    /// SF_DATALESS: the file's content lives in the cloud and reading it would download it.
    private static let dataless: UInt32 = 0x4000_0000
    private static let iCloudDrive = Paths.realHome + "/Library/Mobile Documents"

    static func read(_ url: URL) throws -> ItemInfo {
        let path = Paths.standardized(url)
        return try read(path: path, name: Paths.lastComponent(path))
    }

    /// lstat plus at most two cheap calls. URL resource values are avoided on purpose: prefetching tags,
    /// package and iCloud keys for 100,000 items costs seconds, this costs milliseconds.
    /// AS-051/AS-052: the stat and the volume's UUID are ONE observation (FileOps.observe): through `folder` when the
    /// caller holds the item's folder open (the scanner, once per listing), else through the parent folder opened
    /// here, else (a Trash place) through `witness`. The item itself is never opened.
    static func read(path: String, name diskName: String, in folder: FileOps.Folder? = nil, witness: FileOps.Folder? = nil) throws -> ItemInfo {
        var st = stat()
        let volume: UUID?
        if let folder {
            guard (try? FileOps.requireOneComponent(diskName)) != nil, fstatat(folder.fd, diskName, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
                throw SquaredAwayError.notFound(path: path)
            }
            volume = Int64(st.st_dev) == folder.device ? folder.volume : nil
        } else {
            guard let seen = FileOps.observe(path, witness: witness) else { throw SquaredAwayError.notFound(path: path) }
            (st, volume) = seen
        }
        let type = st.st_mode & S_IFMT

        let kind: FileNode.Kind
        switch type {
        case S_IFLNK: kind = .symlink
        case S_IFDIR: kind = isPackageFolder(path: path, name: diskName) ? .package : .folder
        default: kind = .file
        }

        let stubName = iCloudStubName(diskName, isRegularFile: type == S_IFREG)
        var placeholder = stubName != nil || (st.st_flags & dataless) != 0
        if !placeholder, kind != .folder, Paths.isInside(path, iCloudDrive) {
            let status = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
            placeholder = status?.ubiquitousItemDownloadingStatus == .notDownloaded
        }
        let hiddenFlag = (st.st_flags & UInt32(UF_HIDDEN)) != 0

        return ItemInfo(
            path: path, diskName: diskName, name: stubName ?? diskName, kind: kind,
            size: kind == .file && stubName == nil ? Int64(st.st_size) : nil,
            modified: Date(timespec: st.st_mtimespec),
            created: Date(timespec: st.st_birthtimespec),
            tags: TagStore.names(path),
            isPlaceholder: placeholder,
            isHidden: stubName == nil && (Paths.hasBytePrefix(diskName, ".") || hiddenFlag),
            isSpecial: type == S_IFIFO || type == S_IFCHR || type == S_IFBLK || type == S_IFSOCK,
            identity: FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino),
                                   isDirectory: type == S_IFDIR, isSymlink: type == S_IFLNK, volume: volume),
            snapshot: FileSnapshot(stat: st, kind: kind, volume: volume))
    }

    static func isPackageFolder(_ url: URL) -> Bool {
        isPackageFolder(path: Paths.standardized(url), name: url.lastPathComponent)
    }

    /// Packages always carry an extension, so a folder without one never costs a Launch Services lookup.
    static func isPackageFolder(path: String, name: String) -> Bool {
        let ext = ItemInfo.split(name).ext.lowercased()
        guard !ext.isEmpty else { return false }
        if packageExtensions.contains(ext) { return true }
        return (try? URL(fileURLWithPath: path, isDirectory: true).resourceValues(forKeys: [.isPackageKey]).isPackage) == true
    }

    /// ".Report.pdf.icloud" is the stub iCloud Drive leaves for a file that is not downloaded.
    static func iCloudStubName(_ diskName: String, isRegularFile: Bool) -> String? {
        let bytes = Array(diskName.utf8), suffix = Array(".icloud".utf8)
        guard isRegularFile, bytes.first == 0x2E, bytes.count > suffix.count + 1, bytes.suffix(suffix.count).elementsEqual(suffix) else { return nil }
        return String(decoding: bytes[1..<(bytes.count - suffix.count)], as: UTF8.self)
    }
}

extension FileSnapshot {
    init(stat st: stat, kind: FileNode.Kind, volume: UUID?) {
        self.init(device: Int64(st.st_dev), fileID: UInt64(st.st_ino), size: Int64(st.st_size),
                  modifiedNanoseconds: Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec),
                  changedNanoseconds: Int64(st.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(st.st_ctimespec.tv_nsec),
                  kind: kind, volume: volume)
    }

    /// `witness`: for a Trash place, a folder held open on the item's volume (see FileOps.observe).
    static func of(_ path: String, witness: FileOps.Folder? = nil) -> FileSnapshot? {
        (try? ItemReader.read(path: path, name: Paths.lastComponent(path), witness: witness))?.snapshot
    }

    /// The identity this snapshot records, for isSameItem: volume and inode (the device number only for routing).
    var identity: FileIdentity {
        FileIdentity(device: device, inode: fileID, isDirectory: kind == .folder || kind == .package, isSymlink: kind == .symlink, volume: volume)
    }

    /// The same object as when the snapshot was taken. Identity always, by the volume's UUID and the file ID (a
    /// snapshot without a volume matches nothing, AS-052); for a regular file also its size and modification time,
    /// because a rule chose it by those. Not ctime: the system rewrites metadata (quarantine, Spotlight) on its own.
    /// A folder or package is checked at the top level only.
    func isSameObject(as now: FileSnapshot) -> Bool {
        guard identity.isSameItem(now.identity), kind == now.kind else { return false }
        if kind == .file { return size == now.size && modifiedNanoseconds == now.modifiedNanoseconds }
        return true
    }
}

extension Date {
    init(timespec ts: timespec) {
        self.init(timeIntervalSince1970: TimeInterval(ts.tv_sec) + TimeInterval(ts.tv_nsec) / 1_000_000_000)
    }
}
