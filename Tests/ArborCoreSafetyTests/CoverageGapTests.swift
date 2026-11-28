import Foundation
import Testing
@testable import ArborCore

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

@Suite(.enabled(if: SafetyRuntime.engineAvailable && ProcessInfo.processInfo.environment["ARBOR_SAFETY_SECOND_VOLUME"] != nil), .serialized)
struct CrossVolumeSafetyTests {
    @Test func verifiedCopyTrashesOriginalAndUndoRestoresIt() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let parent = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ARBOR_SAFETY_SECOND_VOLUME"]))
        let destinationRoot = parent.appendingPathComponent("ArborSafety-cross-\(UUID().uuidString)")
        try f.fm.createDirectory(at: destinationRoot, withIntermediateDirectories: false)
        defer { try? f.fm.removeItem(at: destinationRoot) } // only this unique fixture directory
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
        let trashedID = try #require(FileIdentity.of(trash))
        #expect(trashedID.device == sourceID.device && trashedID.inode == sourceID.inode)
        #expect(try Data(contentsOf: URL(fileURLWithPath: trash)) == original)
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(try Data(contentsOf: source) == original)
        #expect(!f.exists(destination))
        await e.roots.stopAccessingAll()
    }

    @Test func failedCrossVolumeCopyPreservesSource() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let parent = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ARBOR_SAFETY_SECOND_VOLUME"]))
        let destinationRoot = parent.appendingPathComponent("ArborSafety-cross-\(UUID().uuidString)")
        try f.fm.createDirectory(at: destinationRoot, withIntermediateDirectories: false)
        defer {
            try? f.fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: destinationRoot.path)
            try? f.fm.removeItem(at: destinationRoot)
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
