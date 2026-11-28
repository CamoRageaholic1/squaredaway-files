import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

@Suite struct DependencySafetyTests {
    @Test func manifestAndLockfileContainNoExternalPackages() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let manifest = try String(contentsOf: repo.appendingPathComponent("Package.swift"), encoding: .utf8)
        let dependency = try NSRegularExpression(pattern: #"\.\s*package\s*\("#)
        #expect(dependency.firstMatch(in: manifest, range: NSRange(manifest.startIndex..., in: manifest)) == nil)
        for path in ["Package.resolved", ".swiftpm/Package.resolved"] {
            let url = repo.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            let pins = object["pins"] as? [Any] ?? (object["object"] as? [String: Any])?["pins"] as? [Any]
            #expect(try #require(pins).isEmpty, "External package pins in \(path)")
        }
        // A source/lockfile tripwire, not a binary provenance proof or vendored-code detector.
    }
}

@Suite(.enabled(if: SafetyRuntime.engineAvailable)) struct RootPersistenceSafetyTests {
    @Test func bookmarkRestoreAndRemovalPersistAcrossEngines() async throws {
        let f = try SafetyFixture(); let first = try await f.live()
        await first.roots.stopAccessingAll()
        let second = try SafetyRuntime.engine(supportDirectory: f.support)
        let restored = try await second.roots.restoreRoots()
        #expect(restored.map { $0.resolvingSymlinksInPath().path }.contains(f.root.resolvingSymlinksInPath().path))
        try await second.roots.removeRoot(f.root)
        await second.roots.stopAccessingAll()
        let third = try SafetyRuntime.engine(supportDirectory: f.support)
        #expect(try await third.roots.restoreRoots().isEmpty)
        await third.roots.stopAccessingAll()
    }
}

/// Real two-volume runs: the source fixture lives on the process's test-owned disk image (so the
/// original's Trash step lands in that image's .Trashes, never ~/.Trash) and the destination on a
/// second per-test image. Two folders on one volume are never substituted. Skipped, not passed,
/// when hdiutil cannot make an image here.
@Suite(.enabled(if: SafetyRuntime.engineAvailable && SafetyDiskImage.shared != nil), .serialized)
struct CrossVolumeSafetyTests {
    private func destinationVolume() throws -> (SafetyDiskImage, URL) {
        let image = try SafetyDiskImage(megabytes: 64)
        let root = image.mount.appendingPathComponent("SquaredAwaySafety-cross-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return (image, URL(fileURLWithPath: root.resolvingSymlinksInPath().path, isDirectory: true))
    }

    @Test func verifiedCopyTrashesOriginalAndUndoRestoresIt() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let (image, destinationRoot) = try destinationVolume()
        defer { image.detach() }
        let source = try f.file("cross-\(UUID().uuidString).txt", String(repeating: "verified bytes", count: 4096))
        let original = try Data(contentsOf: source)
        let sourceID = try #require(FileIdentity.of(source.path))
        let destinationID = try #require(FileIdentity.of(destinationRoot.path))
        try #require(sourceID.device != destinationID.device, "SECOND_VOLUME must be a genuinely different filesystem")
        try await e.roots.addRoot(destinationRoot)
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let preview = try await e.planner.plan(manual: [.move(from: source, to: destination)], roots: [f.root, destinationRoot])
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { !$0.isBlocked && $0.issues.contains(.crossVolume) })
        let run = try await e.applier.apply(preview, progress: { _ in })
        let entry = try #require(run.entries.first { $0.outcome == .done })
        #expect(try Data(contentsOf: destination) == original)
        #expect(!f.exists(source))
        let trash = try #require(entry.sourceTrashPath)
        #expect(volume.owns(trash), "the original must be in the test volume's Trash, not ~/.Trash: \(trash)")
        let trashedID = try #require(FileIdentity.of(trash))
        #expect(trashedID.device == sourceID.device && trashedID.inode == sourceID.inode)
        #expect(try Data(contentsOf: URL(fileURLWithPath: trash)) == original)
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(try Data(contentsOf: source) == original)
        #expect(!f.exists(destination))
        await e.roots.stopAccessingAll()
    }

    /// A cross-volume move is a copy, so everything Finder shows must come across: resource fork,
    /// access-control list, custom xattr, permissions and the modified date (age rules depend on it).
    @Test func crossVolumeMoveKeepsResourceForkACLAndDates() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let (image, destinationRoot) = try destinationVolume()
        defer { image.detach() }
        let source = try f.file("legacy-\(UUID().uuidString).dat", "data fork")
        func setAttribute(_ name: String, _ value: String) throws {
            let data = Data(value.utf8)
            try #require(data.withUnsafeBytes { setxattr(source.path, name, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) } == 0)
        }
        func attribute(_ url: URL, _ name: String) -> String? {
            let n = getxattr(url.path, name, nil, 0, 0, XATTR_NOFOLLOW)
            guard n >= 0 else { return nil }
            var data = Data(count: n)
            _ = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, n, 0, XATTR_NOFOLLOW) }
            return String(decoding: data, as: UTF8.self)
        }
        func acl(_ url: URL) -> String? {
            guard let list = acl_get_link_np(url.path, ACL_TYPE_EXTENDED) else { return nil }
            defer { acl_free(UnsafeMutableRawPointer(list)) }
            guard let text = acl_to_text(list, nil) else { return nil }
            defer { acl_free(text) }
            return String(cString: text)
        }
        try setAttribute("com.apple.ResourceFork", "resource fork bytes")
        try setAttribute("com.squaredaway.safety-custom", "custom")
        // An allow entry only: nothing here can stop the engine from trashing the fixture original.
        let list = try #require(acl_from_text("!#acl 1\ngroup:ABCDEFAB-CDEF-ABCD-EFAB-CDEF0000000C:everyone:12:allow:read\n"))
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        try #require(acl_set_link_np(source.path, ACL_TYPE_EXTENDED, list) == 0)
        try #require(chmod(source.path, 0o640) == 0)
        let old = Date(timeIntervalSince1970: 1_500_000_000)
        try f.fm.setAttributes([.modificationDate: old], ofItemAtPath: source.path)
        let wantedACL = try #require(acl(source))

        try await e.roots.addRoot(destinationRoot)
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let preview = try await e.planner.plan(manual: [.move(from: source, to: destination)], roots: [f.root, destinationRoot])
        try #require(preview.items.first?.issues.contains(.crossVolume) == true)
        let run = try await e.applier.apply(preview, progress: { _ in })
        try #require(run.entries.first?.outcome == .done, "\(String(describing: run.entries.first?.message))")
        if let trash = run.entries.first?.sourceTrashPath { #expect(volume.owns(trash)) }

        #expect(try f.content(destination) == "data fork")
        #expect(attribute(destination, "com.apple.ResourceFork") == "resource fork bytes")
        #expect(attribute(destination, "com.squaredaway.safety-custom") == "custom")
        #expect(acl(destination) == wantedACL)
        let attrs = try f.fm.attributesOfItem(atPath: destination.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o640)
        #expect((attrs[.modificationDate] as? Date) == old)

        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(attribute(source, "com.apple.ResourceFork") == "resource fork bytes")
        #expect(acl(source) == wantedACL)
        #expect(!f.exists(destination))
        await e.roots.stopAccessingAll()
    }

    /// The user empties the Trash after a cross-volume move, then asks for undo. The original no
    /// longer exists anywhere, so the only safe outcomes are: the verified copy comes back to the old
    /// place, or undo says it cannot and leaves the copy alone. The bytes must exist exactly once.
    @Test func undoAfterTrashWasEmptiedBringsTheCopyBackOrLeavesItAlone() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let (image, destinationRoot) = try destinationVolume()
        defer { image.detach() }
        let source = try f.file("emptied-\(UUID().uuidString).txt", "only copy left")
        try await e.roots.addRoot(destinationRoot)
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let preview = try await e.planner.plan(manual: [.move(from: source, to: destination)], roots: [f.root, destinationRoot])
        let run = try await e.applier.apply(preview, progress: { _ in })
        let entry = try #require(run.entries.first { $0.outcome == .done })
        let trash = try #require(entry.sourceTrashPath)
        try #require(volume.owns(trash))
        // "Empty Trash" for this one fixture file, inside the test-owned volume only.
        try f.fm.removeItem(atPath: trash)

        let report = try await e.undoer.undo(run)
        let atSource = try? f.content(source), atDestination = try? f.content(destination)
        if report.restored == 1 {
            #expect(atSource == "only copy left")
            #expect(atDestination == nil, "after a completed undo the copy must not also stay at the destination")
        } else {
            #expect(report.skipped.count == 1)
            #expect(atDestination == "only copy left", "an undo that could not finish must leave the copy alone")
        }
        #expect([atSource, atDestination].compactMap { $0 } == ["only copy left"], "the bytes must exist exactly once")
        await e.roots.stopAccessingAll()
    }

    @Test func failedCrossVolumeCopyPreservesSource() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let (image, destinationRoot) = try destinationVolume()
        defer {
            try? f.fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: destinationRoot.path)
            image.detach()
        }
        let source = try f.file("original", "must survive failed copy")
        try #require(FileIdentity.of(source.path)?.device != FileIdentity.of(destinationRoot.path)?.device)
        try await e.roots.addRoot(destinationRoot)
        let destination = destinationRoot.appendingPathComponent("copy")
        let preview = try await e.planner.plan(manual: [.move(from: source, to: destination)], roots: [f.root, destinationRoot])
        try f.fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: destinationRoot.path)
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.allSatisfy { $0.outcome != .done })
        #expect(try f.content(source) == "must survive failed copy")
        #expect(!f.exists(destination))
        await e.roots.stopAccessingAll()
    }
}
