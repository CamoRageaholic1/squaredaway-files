import Foundation
import Testing
@testable import SquaredAwayCore

/// S17.1a: the undo preview says what undo would do right now, from the journal, without changing anything.
@Suite(.serialized) struct UndoPreviewTests {
    /// Every item under the fixture, by relative path, with its inode: a preview must leave this exactly as it was.
    private func tree(_ d: TempDir) -> [String: UInt64] {
        var out: [String: UInt64] = [:]
        for rel in FileManager.default.enumerator(atPath: d.path)?.allObjects as? [String] ?? [] {
            var st = stat()
            if lstat(d.p(rel), &st) == 0 { out[rel] = UInt64(st.st_ino) }
        }
        return out
    }

    private func reasons(_ report: UndoReport) -> [UUID: String] {
        Dictionary(uniqueKeysWithValues: report.skipped.map { ($0.id, $0.message ?? "") })
    }

    @Test func previewListsTheStoredStepsInUndoOrderAndAgreesWithUndo() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        for n in ["a", "b", "c", "d"] { try d.file(n, n) }
        let run = try await r.run([
            .rename(from: d.at("a"), to: d.at("a2")),    // comes back
            .rename(from: d.at("b"), to: d.at("b2")),    // its old place is taken again
            .move(from: d.at("c"), to: d.at("Sub/c")),   // the user moves it on
            .rename(from: d.at("d"), to: d.at("d2")),    // another file now sits where it went
        ])
        try d.file("b", "new b")
        try FileManager.default.moveItem(atPath: d.p("Sub/c"), toPath: d.p("c-elsewhere"))
        try FileManager.default.removeItem(atPath: d.p("d2")); try d.file("d2", "other")

        let preview = try await r.undoer.undoPreview(for: run)
        #expect(preview.runID == run.id)
        #expect(preview.entries.map(\.id) == run.entries.reversed().map(\.id))
        #expect(Set(preview.blocked.keys) == Set(run.entries[1...].map(\.id)))
        #expect(preview.blocked.values.allSatisfy { !$0.isEmpty })

        let report = try await r.undoer.undo(run)
        #expect(report.restored == preview.entries.count - preview.blocked.count)
        #expect(reasons(report) == preview.blocked)
        #expect(d.read("a") == "a" && d.read("b") == "new b" && d.read("d2") == "other")
    }

    @Test func aRemovedFolderBlocksEveryStepAndUndoSkipsTheSame() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a"); try d.file("b")
        let run = try await r.run([.rename(from: d.at("a"), to: d.at("a2")), .rename(from: d.at("b"), to: d.at("b2"))])
        // The same journal, read by an engine to which the folder is no longer added.
        let removed = try Rig(d, support: r.support, grants: [])
        let preview = try await removed.undoer.undoPreview(for: run)
        #expect(preview.entries.count == 2 && preview.blocked.count == 2)
        let report = try await removed.undoer.undo(run)
        #expect(report.restored == 0)
        #expect(reasons(report) == preview.blocked)
        #expect(d.exists("a2") && d.exists("b2"))
    }

    @Test func previewWritesNothingTakesNoLockAndIgnoresTheCallersCopy() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a"); try d.file("b")
        let run = try await r.run([.rename(from: d.at("a"), to: d.at("a2")), .move(from: d.at("b"), to: d.at("New/b"))])
        let journal = Paths.join(Paths.canonicalFolder(r.log.folder.path), "operations.sqlite")
        func bytes() -> [Data?] { [journal, journal + "-wal"].map { FileManager.default.contents(atPath: $0) } }
        let before = (bytes(), tree(d))

        // A run in progress elsewhere holds the lease: the preview does not need it.
        let lease = try MutationLease.acquire(in: r.log.folder)
        var forged = run
        forged.entries = [forged.entries[0]]
        forged.entries[0].fromPath = "/etc/hosts"
        let preview = try await r.undoer.undoPreview(for: forged)
        lease.release()

        #expect(preview.entries.map(\.id) == run.entries.reversed().map(\.id))
        #expect(preview.entries.map(\.fromPath) == run.entries.reversed().map(\.fromPath))
        #expect(preview.blocked.isEmpty)
        #expect(bytes() == before.0)
        #expect(tree(d) == before.1)
    }

    @Test func aTrashedItemPreviewsAsRestorableAndAFinishedUndoLeavesNothing() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("t", "T")
        let run = try await r.run([.trash(url: d.at("t"))])
        let preview = try await r.undoer.undoPreview(for: run)
        #expect(preview.entries.count == 1 && preview.blocked.isEmpty)
        let report = try await r.undoer.undo(run)
        #expect(report.restored == 1 && d.read("t") == "T")
        let after = try await r.undoer.undoPreview(for: run)
        #expect(after.entries.isEmpty && after.blocked.isEmpty)
    }

    /// AS-025: undo renames b.txt back first, which is what lets it untag a.txt; the preview must see that.
    @Test func aStepThatDependsOnAnEarlierReversalIsPromisedLikeUndoDoes() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a.txt", "A")
        let run = try await r.run([.addTag(url: d.at("a.txt"), tag: "Q"), .rename(from: d.at("a.txt"), to: d.at("b.txt"))])
        #expect(r.done(run) == 2)
        let preview = try await r.undoer.undoPreview(for: run)
        #expect(preview.entries.count == 2 && preview.blocked.isEmpty)
        let report = try await r.undoer.undo(run)
        #expect(report.restored == 2 && report.skipped.isEmpty)
        #expect(d.read("a.txt") == "A" && d.tags("a.txt").isEmpty)
    }

    /// The hard rule: a step counts for a later one only if it is itself unblocked.
    @Test func aBlockedEarlierReversalIsNotCarriedForward() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a.txt", "A")
        let run = try await r.run([.addTag(url: d.at("a.txt"), tag: "Q"), .rename(from: d.at("a.txt"), to: d.at("b.txt"))])
        try d.file("a.txt", "someone else's")   // the rename back is now refused, so the tag step cannot follow it
        let preview = try await r.undoer.undoPreview(for: run)
        #expect(preview.blocked.count == 2)
        let report = try await r.undoer.undo(run)
        #expect(report.restored == 0 && Set(report.skipped.map(\.id)) == Set(preview.blocked.keys))
        #expect(d.read("a.txt") == "someone else's" && d.tags("b.txt") == ["Q"])
    }

    /// SEC-051: a lock or a read-only folder that undo will meet is not promised, and undo refuses with the same reason.
    @Test func locksAndReadOnlyPlacesAreBlockedLikeUndoRefusesThem() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a.txt"); try d.file("b.txt"); try d.file("c.txt")
        let run = try await r.run([
            .rename(from: d.at("a.txt"), to: d.at("a2.txt")),         // the file gets Finder's Locked box
            .move(from: d.at("b.txt"), to: d.at("Ro/b.txt")),         // the folder it is in becomes read-only
            .addTag(url: d.at("c.txt"), tag: "Q"),                    // the file becomes read-only
        ])
        #expect(r.done(run) == 3)
        #expect(chflags(d.p("a2.txt"), UInt32(UF_IMMUTABLE)) == 0)
        #expect(chmod(d.p("Ro"), 0o555) == 0 && chmod(d.p("c.txt"), 0o444) == 0)
        defer { _ = chflags(d.p("a2.txt"), 0); _ = chmod(d.p("Ro"), 0o755); _ = chmod(d.p("c.txt"), 0o644) }

        let preview = try await r.undoer.undoPreview(for: run)
        #expect(preview.blocked.count == 3)
        #expect(preview.blocked[run.entries[0].id]?.contains("locked") == true)
        #expect(preview.blocked[run.entries[1].id]?.contains("read-only") == true)
        #expect(preview.blocked[run.entries[2].id]?.contains("read-only") == true)
        let report = try await r.undoer.undo(run)
        #expect(report.restored == 0)
        #expect(reasons(report) == preview.blocked)
        #expect(d.exists("a2.txt") && d.exists("Ro/b.txt") && d.tags("c.txt") == ["Q"])
    }

    @Test func anUnknownRunIsNotFound() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a")
        var run = try await r.run([.rename(from: d.at("a"), to: d.at("a2"))])
        run.id = UUID()
        await #expect(throws: SquaredAwayError.self) { try await r.undoer.undoPreview(for: run) }
    }
}
