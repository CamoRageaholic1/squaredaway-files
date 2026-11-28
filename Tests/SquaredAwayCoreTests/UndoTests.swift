import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.serialized) struct UndoTests {
    @Test func undoRestoresEverythingInReverseOrder() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "A"); try d.file("b", "B"); try d.folder("Sub"); try d.file("c", "C", tags: ["Keep"])
        let tagsBefore = TagStore.rawEntries(d.p("c"))
        let run = try await r.run([
            .rename(from: d.at("a"), to: d.at("a2")),
            .move(from: d.at("b"), to: d.at("Sub/b")),
            .addTag(url: d.at("c"), tag: "Added"),
        ])
        let raw = TagStore.rawEntries(d.p("c"))
        #expect(raw?.count == 2)
        let report = try await r.undoer.undo(run)
        #expect(report.restored == 3 && report.skipped.isEmpty)
        #expect(report.removedFolders.isEmpty)   // "Sub" existed before the run, so it stays
        #expect(d.read("a") == "A" && d.read("b") == "B" && !d.exists("a2") && !d.exists("Sub/b"))
        #expect(TagStore.rawEntries(d.p("c")) == tagsBefore)   // the existing entry is byte-identical
        let stored = try #require(try await r.undoer.lastRun())
        #expect(stored.isUndone && stored.entries.allSatisfy { $0.outcome == .undone })
    }

    @Test func undoNeverMovesReplacementsOrOverwrites() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        for n in ["p", "q", "s"] { try d.file(n, n.uppercased()) }
        let run = try await r.run([
            .rename(from: d.at("p"), to: d.at("p2")),     // original spot gets reoccupied
            .rename(from: d.at("q"), to: d.at("q2")),     // user moves it again
            .rename(from: d.at("s"), to: d.at("s2")),     // user replaces it at the destination
        ])
        try d.file("p", "new p")
        try FileManager.default.moveItem(atPath: d.p("q2"), toPath: d.p("q-user"))
        try FileManager.default.moveItem(atPath: d.p("s2"), toPath: d.p("s-user")); try d.file("s2", "unrelated")
        let report = try await r.undoer.undo(run)
        #expect(report.restored == 0 && report.skipped.count == 3)
        #expect(report.skipped.allSatisfy { $0.message?.isEmpty == false })
        #expect(d.read("p") == "new p" && d.read("p2") == "P")
        #expect(d.read("q-user") == "Q" && !d.exists("q"))
        #expect(d.read("s2") == "unrelated" && d.read("s-user") == "S" && !d.exists("s"))
    }

    @Test func undoTwiceAndStaleRunValuesDoNothing() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "A")
        var run = try await r.run([.rename(from: d.at("a"), to: d.at("b"))])
        #expect(try await r.undoer.undo(run).restored == 1)
        try d.file("b", "new b")
        run.entries = run.entries.map { var e = $0; e.outcome = .done; return e }   // a tampered copy is ignored
        #expect(try await r.undoer.undo(run).restored == 0)
        #expect(d.read("a") == "A" && d.read("b") == "new b")
        await #expect(throws: SquaredAwayError.self) {
            _ = try await r.undoer.undo(OperationRun(ruleSetName: "nope", entries: []))
        }
    }

    @Test func undoAfterRelaunch() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "A")
        let run = try await r.run([.move(from: d.at("a"), to: d.at("Sub/a"))])
        let relaunched = try Rig(d, support: r.support)
        let loaded = try #require(try await relaunched.undoer.recentRuns(limit: 5).first)
        #expect(loaded.id == run.id && loaded.ruleSetName == "Move")
        #expect(try await relaunched.undoer.undo(loaded).restored == 1)
        #expect(d.read("a") == "A")
    }

    @Test func existingTagIsNeverRemoved() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("c", tags: ["Work"])
        let run = try await r.run([.addTag(url: d.at("c"), tag: "work")])
        #expect(run.entries.first?.outcome == .skipped)
        _ = try await r.undoer.undo(run)
        #expect(d.tags("c") == ["Work"])
    }

    @Test func undoIsBusyWhileAnotherRunHoldsTheLease() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a")
        let run = try await r.run([.rename(from: d.at("a"), to: d.at("b"))])
        let lease = try MutationLease.acquire(in: r.log.folder)
        await #expect(throws: SquaredAwayError.busy) { _ = try await r.undoer.undo(run) }
        lease.release()
        #expect(try await r.undoer.undo(run).restored == 1)
    }

    @Test func trashAndUndoThroughTheRealTrash() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        let name = "SquaredAwayCoreTests-trash-\(UUID().uuidString)"
        try d.file(name, "recoverable")
        let run = try await r.run([.trash(url: d.at(name))])
        let entry = try #require(run.entries.first)
        let trashed = try #require(entry.toPath)
        #expect(entry.outcome == .done && !d.exists(name) && FileIdentity.exists(trashed))
        let report = try await r.undoer.undo(run)
        #expect(report.restored == 1 && d.read(name) == "recoverable" && !FileIdentity.exists(trashed))
    }
}

@Suite(.serialized) struct UndoFolderTests {
    @Test func undoReportsTheEmptyFoldersItSentToTheTrash() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        let unique = "SquaredAwayCoreTests-made-\(UUID().uuidString)"
        try d.file("a", "A"); try d.folder("Kept")
        let run = try await r.run([.move(from: d.at("a"), to: d.at("\(unique)/a"))])
        #expect(d.exists("\(unique)/a"))
        let report = try await r.undoer.undo(run)
        #expect(report.restored == 1 && d.read("a") == "A")
        #expect(report.removedFolders.map { Paths.lastComponent($0) } == [unique])
        #expect(!d.exists(unique) && d.exists("Kept"))
    }
}

@Suite(.serialized) struct RecoveryReportTests {
    @Test func reportFindsItemsByIdentityAndCheckAgainMakesThemUndoable() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("moved", "M"); try d.file("stayed", "S")
        let run = UUID(), a = UUID(), b = UUID()
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "crash", entries: [
            OperationLog.Entry(id: a, position: 0, kind: "rename", fromPath: d.p("moved"), toPath: d.p("moved2"), state: .pending, crossVolume: false),
            OperationLog.Entry(id: b, position: 1, kind: "rename", fromPath: d.p("stayed"), toPath: d.p("stayed2"), state: .pending, crossVolume: false)])
        for (id, name) in [(a, "moved"), (b, "stayed")] {
            try await r.log.markStarted(id, original: try #require(FileIdentity.of(d.p(name))))
            try await r.log.finish(id, .needsRecovery, message: "unproven")
        }
        try await r.log.finishRun(run, completion: .needsRecovery)
        try FileManager.default.moveItem(atPath: d.p("moved"), toPath: d.p("moved2"))
        let stored = try #require(try await r.undoer.recentRuns(limit: 1).first)

        let before = d.snapshot()
        let report = try await r.undoer.recoveryReport(for: stored)
        #expect(d.snapshot() == before)
        let byID = Dictionary(uniqueKeysWithValues: report.items.map { ($0.id, $0) })
        #expect(byID[a]?.places == [.destination(d.p("moved2"))] && byID[a]?.canUndoAfterCheck == true)
        #expect(byID[b]?.places == [.original(d.p("stayed"))])
        #expect(report.items.allSatisfy { !$0.explanation.isEmpty })

        let after = try await r.undoer.checkAgain(stored)
        #expect(after.items.isEmpty)
        let undo = try await r.undoer.undo(stored)
        #expect(undo.restored == 1 && d.read("moved") == "M" && d.read("stayed") == "S")
    }
}

@Suite(.serialized) struct ForgedUndoTests {
    @Test func forgedTrashEntryCannotPullAFileThatIsNotInTheTrash() async throws {
        let d = try TempDir(); defer { d.remove() }
        let outside = try TempDir("outside"); defer { outside.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try outside.file("victim", "never granted")
        let victim = try #require(FileIdentity.of(outside.p("victim")))
        let run = UUID(), id = UUID()
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "forged", entries: [
            OperationLog.Entry(id: id, position: 0, kind: "trash", fromPath: d.p("pulled-in"), state: .pending, crossVolume: false)])
        try await r.log.markStarted(id, original: victim)
        try await r.log.finish(id, .done, toPath: outside.p("victim"), result: FileSnapshot.of(outside.p("victim")))
        try await r.log.finishRun(run, completion: .completed)
        let stored = try #require(try await r.undoer.lastRun())
        let report = try await r.undoer.undo(stored)
        #expect(report.restored == 0 && report.skipped.count == 1)
        #expect(outside.read("victim") == "never granted" && !d.exists("pulled-in"))
    }
}
