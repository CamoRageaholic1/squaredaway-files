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
    var identity: FileIdentity

    var url: URL { URL(fileURLWithPath: path, isDirectory: kind == .folder || kind == .package) }

    var node: FileNode {
        FileNode(id: url.standardizedFileURL, name: name, kind: kind, size: size, modified: modified,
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
    private static let tagsAttribute = "com.apple.metadata:_kMDItemUserTags"
    private static let iCloudDrive = Paths.realHome + "/Library/Mobile Documents"

    static func read(_ url: URL) throws -> ItemInfo {
        let path = Paths.standardized(url)
        return try read(path: path, name: Paths.lastComponent(path))
    }

    /// lstat plus at most two cheap calls. URL resource values are avoided on purpose: prefetching tags,
    /// package and iCloud keys for 100,000 items costs seconds, this costs milliseconds.
    static func read(path: String, name diskName: String) throws -> ItemInfo {
        var st = stat()
        guard lstat(path, &st) == 0 else { throw ArborError.notFound(path: path) }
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
            tags: readTags(path),
            isPlaceholder: placeholder,
            isHidden: stubName == nil && (diskName.hasPrefix(".") || hiddenFlag),
            identity: FileIdentity(device: Int64(st.st_dev), inode: UInt64(st.st_ino),
                                   isDirectory: type == S_IFDIR, isSymlink: type == S_IFLNK))
    }

    /// Finder tags straight from their extended attribute, without following a symlink (the URL APIs
    /// would report, and set, the link target's tags). Each entry is "Name" or "Name\n<color number>".
    static func readTags(_ path: String) -> [String] {
        let size = getxattr(path, tagsAttribute, nil, 0, 0, XATTR_NOFOLLOW)
        guard size > 0, size < 1 << 20 else { return [] }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(path, tagsAttribute, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        guard read > 0,
              let list = try? PropertyListSerialization.propertyList(from: data.prefix(read), format: nil) as? [String]
        else { return [] }
        return list.map { $0.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? $0 }.filter { !$0.isEmpty }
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
        guard isRegularFile, diskName.hasPrefix("."), diskName.hasSuffix(".icloud") else { return nil }
        let inner = diskName.dropFirst().dropLast(".icloud".count)
        return inner.isEmpty ? nil : String(inner)
    }
}

extension Date {
    init(timespec ts: timespec) {
        self.init(timeIntervalSince1970: TimeInterval(ts.tv_sec) + TimeInterval(ts.tv_nsec) / 1_000_000_000)
    }
}
