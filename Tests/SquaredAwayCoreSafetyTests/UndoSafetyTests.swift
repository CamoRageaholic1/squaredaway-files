import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct UndoSafetyTests {
    @Test func undoRunsInReverseOrder() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let a = try f.file("a", "chain")
        let b = f.root.appendingPathComponent("b")
        // Both operations refer to a source present at preview time. Undo must rename it back
        // before removing the tag at the original path; a fabricated future-source chain is invalid now.
        let run = try await f.apply(e, [f.item(.addTag(url: a, tag: "SquaredAwayReverseOrder")), f.item(.rename(from: a, to: b))])
        #expect(run.entries.filter { $0.outcome == .done }.count == 2)
        #expect(try f.content(b) == "chain")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 2); #expect(report.skipped.isEmpty)
        #expect(try f.content(a) == "chain"); #expect(!f.exists(b))
        let node = try #require(try await e.scanner.children(of: f.root).first { $0.url == a })
        #expect(!node.tags.contains("SquaredAwayReverseOrder"))
    }

    @Test func partialFailureDoesNotStopRemainingItems() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let a = try f.file("a", "A"); let b = try f.file("b", "B")
        let aa = f.root.appendingPathComponent("aa"); let bb = f.root.appendingPathComponent("bb")
        let run = try await f.apply(e, [f.item(.move(from: a, to: aa)),
            f.item(.move(from: f.root.appendingPathComponent("missing"), to: f.root.appendingPathComponent("unused"))),
            f.item(.move(from: b, to: bb))])
        #expect(run.entries.count == 3)
        #expect(run.entries.filter { $0.outcome == .done }.count == 2)
        #expect(try f.content(aa) == "A"); #expect(try f.content(bb) == "B")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 2)
        #expect(try f.content(a) == "A"); #expect(try f.content(b) == "B")
    }

    @Test func undoDoesNotOverwriteReoccupiedSource() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "original"); let dest = f.root.appendingPathComponent("b")
        let run = try await f.apply(e, [f.item(.move(from: source, to: dest))])
        _ = try f.file("a", "new occupant")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 0); #expect(report.skipped.count == 1)
        #expect(try f.content(source) == "new occupant"); #expect(try f.content(dest) == "original")
    }

    @Test func undoSkipsFileMovedAgainByUser() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "original"); let dest = f.root.appendingPathComponent("b")
        let third = f.root.appendingPathComponent("user-moved")
        let run = try await f.apply(e, [f.item(.move(from: source, to: dest))])
        try f.fm.moveItem(at: dest, to: third)
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 0); #expect(report.skipped.count == 1)
        #expect(!f.exists(source)); #expect(try f.content(third) == "original")
    }

    @Test func undoMustNotMoveReplacementAtOldDestination() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "original"); let dest = f.root.appendingPathComponent("b")
        let third = f.root.appendingPathComponent("user-moved")
        let run = try await f.apply(e, [f.item(.move(from: source, to: dest))])
        try f.fm.moveItem(at: dest, to: third)
        _ = try f.file("b", "unrelated replacement")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 0); #expect(report.skipped.count == 1)
        #expect(!f.exists(source))
        #expect(try f.content(dest) == "unrelated replacement")
        #expect(try f.content(third) == "original")
    }

    @Test func undoTwiceIsIdempotentEvenWithStaleRunValue() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "original"); let dest = f.root.appendingPathComponent("b")
        let run = try await f.apply(e, [f.item(.move(from: source, to: dest))])
        let first = try await e.undoer.undo(run)
        #expect(first.restored == 1)
        // Recreate the old destination after undo; stale run objects cannot authorize another move.
        _ = try f.file("b", "new file")
        let second = try await e.undoer.undo(run)
        #expect(second.restored == 0)
        #expect(try f.content(source) == "original"); #expect(try f.content(dest) == "new file")
    }

    @Test func undoSurvivesRelaunch() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "persistent"); let dest = f.root.appendingPathComponent("b")
        let run = try await f.apply(e, [f.item(.move(from: source, to: dest))])
        await e.roots.stopAccessingAll()
        let relaunched = try SafetyRuntime.engine(supportDirectory: f.support)
        _ = try await relaunched.roots.restoreRoots()
        let loaded = try #require(try await relaunched.undoer.lastRun())
        #expect(loaded.id == run.id)
        let report = try await relaunched.undoer.undo(loaded)
        #expect(report.restored == 1); #expect(try f.content(source) == "persistent")
    }

    @Test func unwritableLogPreventsEveryMutation() async throws {
        let f = try SafetyFixture()
        let invalidSupport = try f.file("support-is-a-file", "not a directory", under: f.base)
        let source = try f.file("a", "must survive"); let dest = f.root.appendingPathComponent("b")
        do {
            let e = try SafetyRuntime.engine(supportDirectory: invalidSupport)
            try await e.roots.addRoot(f.root)
            _ = try await f.apply(e, [f.item(.move(from: source, to: dest))])
        } catch { /* refusing to construct or apply is acceptable */ }
        #expect(try f.content(source) == "must survive"); #expect(!f.exists(dest))
    }

    @Test func trashRecordsRecoverableLocationAndUndoRestores() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("SquaredAwaySafety-trash-\(UUID().uuidString)", "recoverable")
        let preview = try await f.plan(e, .moveToTrash)
        let run = try await e.applier.apply(preview, progress: { _ in })
        let entry = try #require(run.entries.first { $0.outcome == .done })
        let trash = URL(fileURLWithPath: try #require(entry.toPath))
        #expect(!f.exists(source)); #expect(f.exists(trash))
        #expect(trash.pathComponents.contains(".Trash") || trash.pathComponents.contains(".Trashes"))
        #expect(try f.content(trash) == "recoverable")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1); #expect(try f.content(source) == "recoverable")
        #expect(!f.exists(trash))
    }
}
