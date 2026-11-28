import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct ScannerSafetyTests {
    @Test(arguments: ["app", "xcodeproj", "photoslibrary", "bundle"])
    func packagesAreAtomicAndMoveWhole(extension suffix: String) async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let package = try f.folder("Example.\(suffix)")
        let payload = String(repeating: "p", count: 131_072)
        _ = try f.file("Example.\(suffix)/Contents/Resources/data", payload)
        let children = try await e.scanner.children(of: f.root)
        let node = try #require(children.first { $0.name == package.lastPathComponent })
        #expect(node.kind == .package); #expect(!node.isExpandable)
        #expect(children.count == 1)
        let summary = try await finalSummary(e, f.root)
        #expect(summary.isFinal); #expect(summary.itemCount == 1)
        // At least the actual payload, not merely the directory inode's logical size.
        #expect(summary.totalSize >= Int64(payload.utf8.count))
        let preview = try await f.plan(e, .rename(template: "Renamed.\(suffix)"), conditions: [.isKind(.package)])
        #expect(preview.items.count == 1)
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.filter { $0.outcome == .done }.count == 1)
        #expect(try f.content(f.root.appendingPathComponent("Renamed.\(suffix)/Contents/Resources/data")) == payload)
    }

    @Test func symlinkLoopAndFolderLinkAreNeverFollowed() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        _ = try f.file("outside-payload", String(repeating: "x", count: 100_000), under: f.outside)
        try f.fm.createSymbolicLink(at: f.root.appendingPathComponent("loop"), withDestinationURL: f.root)
        try f.fm.createSymbolicLink(at: f.root.appendingPathComponent("external"), withDestinationURL: f.outside)
        let children = try await e.scanner.children(of: f.root)
        #expect(children.count == 2)
        #expect(children.allSatisfy { $0.kind == .symlink && !$0.isExpandable })
        let summary = try await finalSummary(e, f.root)
        #expect(summary.isFinal); #expect(summary.itemCount == 2)
        #expect(summary.totalSize < 100_000)
        // Direct requests on links must also reject or return no target contents.
        do {
            let linked = try await e.scanner.children(of: f.root.appendingPathComponent("external"))
            #expect(linked.isEmpty)
        } catch { /* no-follow rejection */ }
    }

    @Test func movingSymlinkMovesLinkOnly() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let target = try f.file("target", "target bytes", under: f.outside)
        let source = f.root.appendingPathComponent("link"); let dest = f.root.appendingPathComponent("renamed-link")
        try f.fm.createSymbolicLink(at: source, withDestinationURL: target)
        let run = try await f.apply(e, [f.item(.move(from: source, to: dest))])
        #expect(run.entries.filter { $0.outcome == .done }.count == 1)
        #expect(!f.exists(source))
        #expect(try f.fm.destinationOfSymbolicLink(atPath: dest.path) == target.path)
        #expect(try f.content(target) == "target bytes")
    }

    @Test func placeholderIsFlaggedAndBlockedWithoutReading() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let stub = try f.file(".report.pdf.icloud", "fake placeholder")
        try f.fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: stub.path)
        defer { try? f.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stub.path) }
        let children = try await e.scanner.children(of: f.root)
        let node = try #require(children.first { $0.url.lastPathComponent == stub.lastPathComponent })
        #expect(node.isICloudPlaceholder)
        let preview = try await f.plan(e, .rename(template: "renamed"))
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { $0.issues.contains(.iCloudNotDownloaded) && $0.isBlocked })
        _ = try await e.applier.apply(preview, progress: { _ in })
        #expect(f.exists(stub)); #expect(!f.exists(f.root.appendingPathComponent("renamed")))
        // Permission denial catches many accidental reads, not a syscall-level proof of no reads.
    }

    @Test func ignoredMetadataDoesNotHideOrdinaryDotfiles() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        for name in [".DS_Store", "._resource", ".hidden", "ordinary"] { _ = try f.file(name) }
        _ = try f.folder("Backups.backupdb")
        let names = Set(try await e.scanner.children(of: f.root).map(\.name))
        #expect(!names.contains(".DS_Store")); #expect(!names.contains("._resource"))
        #expect(!names.contains("Backups.backupdb"))
        #expect(names.contains(".hidden")); #expect(names.contains("ordinary"))
    }

    @Test func twentyThousandFileSummaryAndCancellation() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        for index in 0..<20_000 { _ = try f.file("tree/\(index / 200)/\(index)", "x") }
        let start = Date()
        let summary = try await finalSummary(e, f.root)
        #expect(summary.isFinal)
        #expect(summary.itemCount >= 20_000); #expect(summary.totalSize >= 20_000)
        #expect(Date().timeIntervalSince(start) < 30)
        let task = Task {
            for try await _ in e.scanner.summarize(f.root) { try Task.checkCancellation() }
        }
        try await Task.sleep(nanoseconds: 10_000_000)
        let cancelled = Date(); task.cancel()
        _ = await task.result
        #expect(Date().timeIntervalSince(cancelled) < 2)
        // Consumer latency only; source audit must check that producer traversal also stops.
    }
}
