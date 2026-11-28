import Foundation
import Testing
@testable import SquaredAwayCore

@Suite struct ScannerTests {
    let scanner = FileSystemScanner()

    @Test func listsOneLevelInFinderOrderWithMetadata() async throws {
        let d = try TempDir(); defer { d.remove() }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try d.bytes("b.txt", count: 12)
        try d.file("a10.txt"); try d.file("a2.txt", modified: date, tags: ["Red", "Work"])
        try d.file("Sub/deep.txt")
        try d.file(".hidden")

        let nodes = try await scanner.children(of: d.url)
        #expect(nodes.map(\.name) == [".hidden", "a2.txt", "a10.txt", "b.txt", "Sub"])
        let a2 = try #require(nodes.first { $0.name == "a2.txt" })
        #expect(a2.kind == .file && a2.size == 1 && a2.tags == ["Red", "Work"])
        #expect(abs(a2.modified!.timeIntervalSince(date)) < 1)
        #expect(nodes.first { $0.name == "b.txt" }?.size == 12)
        let sub = try #require(nodes.first { $0.name == "Sub" })
        #expect(sub.kind == .folder && sub.isExpandable && sub.size == nil && sub.itemCount == nil)
        #expect(sub.url.path == d.p("Sub"))
    }

    @Test func skipsSystemBookkeeping() async throws {
        let d = try TempDir(); defer { d.remove() }
        for name in [".DS_Store", "._photo.jpg", ".localized", "Icon\r", ".Spotlight-V100"] { try d.file(name) }
        try d.folder("Backups.backupdb/x"); try d.folder("2026-11-27-231500.backup")
        try d.file("keep.txt")
        let names = try await scanner.children(of: d.url).map(\.name)
        #expect(names == ["keep.txt"])
    }

    @Test func packagesAreSingleItemsNeverDescended() async throws {
        let d = try TempDir(); defer { d.remove() }
        for pkg in ["Tool.app", "Proj.xcodeproj", "Lib.photoslibrary", "X.bundle"] {
            try d.bytes("\(pkg)/Contents/inner.bin", count: 100)
        }
        let nodes = try await scanner.children(of: d.url)
        #expect(nodes.count == 4)
        #expect(nodes.allSatisfy { $0.kind == .package && !$0.isExpandable })
        #expect(try await scanner.children(of: d.at("Tool.app")).isEmpty)
    }

    @Test func symlinksAreNeverFollowed() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("Real/inside.txt")
        try d.link("toReal", to: d.p("Real"))
        try d.link("loopA", to: d.p("loopB")); try d.link("loopB", to: d.p("loopA"))
        try d.link("Real/up", to: d.path)    // a cycle back to the root

        let nodes = try await scanner.children(of: d.url)
        let link = try #require(nodes.first { $0.name == "toReal" })
        #expect(link.kind == .symlink && !link.isExpandable)
        #expect(try await scanner.children(of: d.at("toReal")).isEmpty)

        var last: FolderSummary?
        for try await s in scanner.summarize(d.url) { last = s }
        // Real, inside.txt, up, toReal, loopA, loopB
        #expect(last?.isFinal == true && last?.itemCount == 6 && last?.totalSize == 1)
    }

    @Test func iCloudStubIsFlaggedAndNeverRead() async throws {
        let d = try TempDir(); defer { d.remove() }
        let stub = try d.file(".Report.pdf.icloud", "<plist/>")
        chmod(stub.path, 0)   // if anything opened it, this test would see an error
        defer { chmod(stub.path, 0o644) }
        let node = try #require(try await scanner.children(of: d.url).first)
        #expect(node.name == "Report.pdf" && node.isICloudPlaceholder && node.size == nil)
        #expect(node.url.path == stub.path)
    }

    @Test func summarizeStreamsAndCountsPackagesOnce() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.bytes("a.txt", count: 10)
        try d.bytes("Sub/b.txt", count: 20)
        try d.bytes("Sub/Deeper/c.txt", count: 30)
        try d.bytes("App.app/Contents/MacOS/bin", count: 1000)
        try d.bytes("App.app/Contents/Info.plist", count: 5)
        try d.file(".DS_Store")

        var all: [FolderSummary] = []
        for try await s in scanner.summarize(d.url) { all.append(s) }
        let last = try #require(all.last)
        #expect(last.isFinal && all.dropLast().allSatisfy { !$0.isFinal })
        // a.txt, Sub, b.txt, Deeper, c.txt, App.app
        #expect(last.itemCount == 6)
        // Files count their bytes; a package counts its allocated blocks (its size on disk).
        let appOnDisk = allocated(under: d.p("App.app"))
        #expect(appOnDisk > 0)
        #expect(last.totalSize == 10 + 20 + 30 + appOnDisk)

        var pkg: FolderSummary?
        for try await s in scanner.summarize(d.at("App.app")) { pkg = s }
        #expect(pkg?.itemCount == 1 && pkg?.totalSize == appOnDisk)
    }

    @Test func sparsePackagePayloadCountsAllocationNotLength() async throws {
        let d = try TempDir(); defer { d.remove() }
        let file = try d.file("Disk.bundle/Contents/sparse", "")
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 64 << 20); try handle.close()
        var last: FolderSummary?
        for try await s in scanner.summarize(d.url) { last = s }
        #expect(last?.itemCount == 1)
        #expect(try #require(last?.totalSize) < 1 << 20)
    }

    @Test func hugeSparseFilesSaturateInsteadOfTrapping() async throws {
        let d = try TempDir(); defer { d.remove() }
        for i in 0..<600 {
            let fd = open(d.p("sparse-\(i)"), O_CREAT | O_WRONLY, 0o600)
            #expect(ftruncate(fd, 16 << 50) == 0)
            close(fd)
        }
        var last: FolderSummary?
        for try await s in scanner.summarize(d.url) { last = s }
        #expect(last?.isFinal == true && last?.itemCount == 600 && last?.totalSize == Int64.max)
    }

    /// Independent of the engine: du-style sum of st_blocks.
    private func allocated(under path: String) -> Int64 {
        var total: Int64 = 0
        var st = stat()
        if lstat(path, &st) == 0 { total += Int64(st.st_blocks) * 512 }
        let e = FileManager.default.enumerator(atPath: path)
        while let rel = e?.nextObject() as? String {
            if lstat(path + "/" + rel, &st) == 0 { total += Int64(st.st_blocks) * 512 }
        }
        return total
    }

    @Test func missingFolderThrows() async throws {
        let d = try TempDir(); defer { d.remove() }
        await #expect(throws: SquaredAwayError.self) { try await scanner.children(of: d.at("nope")) }
        await #expect(throws: (any Error).self) { for try await _ in scanner.summarize(d.at("nope")) {} }
    }

    @Test func largeTreeOpensFastAndSummaryCancels() async throws {
        let d = try TempDir("large"); defer { d.remove() }
        // Not FileManager.createFile: it writes through the system temp folder, which the write jail denies.
        func touch(_ path: String) { let fd = open(path, O_CREAT | O_WRONLY | O_CLOEXEC, 0o600); if fd >= 0 { close(fd) } }
        for f in 0..<20 {
            let folder = try d.folder("f\(f)")
            for i in 0..<1_000 { touch(folder.path + "/file\(i).dat") }
        }
        for i in 0..<20_000 { touch(d.p("top\(i).dat")) }

        let start = Date()
        let top = try await scanner.children(of: d.url)
        #expect(top.count == 20_020)
        #expect(Date().timeIntervalSince(start) < 3, "first level of a 40,000-item tree took too long")

        let begun = Date()
        let consumer = Task { () -> Int in
            var n = 0
            for try await _ in scanner.summarize(d.url) { n += 1; if n == 1 { break } }
            return n
        }
        #expect(try await consumer.value == 1)
        #expect(Date().timeIntervalSince(begun) < 2)

        var final: FolderSummary?
        for try await s in scanner.summarize(d.url) { final = s }
        #expect(final?.itemCount == 40_020)
    }
}
