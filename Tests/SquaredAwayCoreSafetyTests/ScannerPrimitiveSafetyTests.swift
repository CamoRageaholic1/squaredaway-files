import Foundation
import Testing
@testable import SquaredAwayCore

// The scanner is independently available before the live facade; do not hide its results behind that gate.
@Suite(.serialized) struct ScannerPrimitiveSafetyTests {
    @Test func physicalScanDoesNotFollowLoopOrExternalFolderLink() async throws {
        let f = try SafetyFixture(); let scanner = FileSystemScanner()
        _ = try f.file("external", String(repeating: "x", count: 100_000), under: f.outside)
        let loop = f.root.appendingPathComponent("loop")
        let external = f.root.appendingPathComponent("external")
        try f.fm.createSymbolicLink(at: loop, withDestinationURL: f.root)
        try f.fm.createSymbolicLink(at: external, withDestinationURL: f.outside)
        let nodes = try await scanner.children(of: f.root)
        #expect(nodes.count == 2); #expect(nodes.allSatisfy { $0.kind == .symlink })
        #expect(try await scanner.children(of: external).isEmpty)
        let summary = try await summarize(scanner, f.root)
        #expect(summary.itemCount == 2); #expect(summary.totalSize == 0)
        let linkedSummary = try await summarize(scanner, external)
        #expect(linkedSummary.itemCount == 1); #expect(linkedSummary.totalSize == 0)
    }

    @Test(arguments: ["app", "xcodeproj", "photoslibrary", "bundle"])
    func packageTreeIsAtomic(extension suffix: String) async throws {
        let f = try SafetyFixture(); let scanner = FileSystemScanner()
        let package = try f.folder("Example.\(suffix)")
        _ = try f.file("Example.\(suffix)/Contents/payload", String(repeating: "x", count: 4096))
        let nodes = try await scanner.children(of: f.root)
        #expect(nodes.count == 1); #expect(nodes.first?.kind == .package)
        #expect(try await scanner.children(of: package).isEmpty)
        let summary = try await summarize(scanner, f.root)
        #expect(summary.itemCount == 1); #expect(summary.totalSize >= 4096)
    }

    @Test func packageSizeUsesAllocatedSpaceForSparsePayload() async throws {
        let f = try SafetyFixture(); let scanner = FileSystemScanner()
        let file = try f.file("Sparse.app/Contents/sparse", "")
        let handle = try FileHandle(forWritingTo: file)
        let logicalSize: UInt64 = 16 * 1024 * 1024
        try handle.truncate(atOffset: logicalSize); try handle.close()
        let values = try file.resourceValues(forKeys: [.fileAllocatedSizeKey, .totalFileAllocatedSizeKey])
        let allocated = try #require(values.totalFileAllocatedSize ?? values.fileAllocatedSize)
        try #require(allocated < Int(logicalSize), "Fixture filesystem must create a sparse file")
        let summary = try await summarize(scanner, f.root)
        #expect(summary.itemCount == 1)
        #expect(summary.totalSize < Int64(logicalSize), "Package on-disk size must not count sparse holes as allocated bytes")
    }

    @Test func unreadablePlaceholderIsVisibleAndFlagged() async throws {
        let f = try SafetyFixture(); let scanner = FileSystemScanner()
        let stub = try f.file(".cloud.pdf.icloud")
        try f.fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: stub.path)
        defer { try? f.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stub.path) }
        let nodes = try await scanner.children(of: f.root)
        let node = try #require(nodes.first)
        #expect(node.isICloudPlaceholder); #expect(node.size == nil)
        #expect(node.url.lastPathComponent == stub.lastPathComponent)
    }

    @Test func metadataIgnoreListPreservesOrdinaryHiddenFiles() async throws {
        let f = try SafetyFixture(); let scanner = FileSystemScanner()
        for name in [".DS_Store", "._fork", ".hidden", "visible"] { _ = try f.file(name) }
        _ = try f.folder("Backups.backupdb")
        let nodes = try await scanner.children(of: f.root)
        #expect(Set(nodes.map(\.name)) == Set([".hidden", "visible"]))
    }

    @Test func largeTreeSummaryAndCancellation() async throws {
        let f = try SafetyFixture(); let scanner = FileSystemScanner()
        for index in 0..<20_000 { _ = try f.file("tree/\(index / 200)/\(index)", "x") }
        let start = Date()
        let summary = try await summarize(scanner, f.root)
        #expect(summary.isFinal); #expect(summary.itemCount >= 20_000)
        #expect(summary.totalSize == 20_000)
        #expect(Date().timeIntervalSince(start) < 30)
        let task = Task {
            for try await _ in scanner.summarize(f.root) { try Task.checkCancellation() }
        }
        try await Task.sleep(nanoseconds: 10_000_000)
        let cancelled = Date(); task.cancel(); _ = await task.result
        #expect(Date().timeIntervalSince(cancelled) < 2)
    }

    @Test(arguments: ["Backups.backupdb", ".Backups.backupdb", "MobileBackups", ".MobileBackups",
                       "2026-11-27-231500.backup", "2026-11-27-231500.inprogress", "2026-11-27-231500.previous"])
    func timeMachineBookkeepingIsNotScanned(name: String) async throws {
        let f = try SafetyFixture(); let scanner = FileSystemScanner()
        _ = try f.file(name + "/hidden-payload", "ignored")
        _ = try f.file("ordinary", "x")
        #expect(try await scanner.children(of: f.root).map(\.name) == ["ordinary"])
        let summary = try await summarize(scanner, f.root)
        #expect(summary.itemCount == 1); #expect(summary.totalSize == 1)
    }

    private func summarize(_ scanner: FileSystemScanner, _ url: URL) async throws -> FolderSummary {
        var result: FolderSummary?
        for try await summary in scanner.summarize(url) { result = summary }
        return try #require(result)
    }
}
