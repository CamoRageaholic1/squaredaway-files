import Darwin
import Foundation
import SQLite3
import Testing
@testable import SquaredAwayCore

/// The undo confirmation must show what undo will really do. `undoPreview(for:)` is the engine's
/// answer; these tests hold it to three promises, each checked against the undo that follows:
///   1. `blocked` is exactly the set of entries undo then skips;
///   2. the entries not blocked are exactly the ones undo then restores, and `entries` is the stored
///      run's undoable entries in undo order (last change first), never the caller's copy;
///   3. asking for a preview changes nothing: the fixture tree and the journal read the same after it.
/// Renames only, inside one folder: nothing is trashed and no folder is created.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct UndoPreviewSafetyTests {
    /// Applies `count` renames (item-i.txt -> item-i-moved.txt) and returns the run and the URLs.
    private func appliedRun(_ f: SafetyFixture, _ e: SquaredAwayEngine, count: Int = 3) async throws
        -> (OperationRun, sources: [URL], destinations: [URL]) {
        var sources: [URL] = [], destinations: [URL] = []
        for i in 0..<count {
            sources.append(try f.file("item-\(i).txt", "payload-\(i)"))
            destinations.append(f.root.appendingPathComponent("item-\(i)-moved.txt"))
        }
        let run = try await f.apply(e, zip(sources, destinations).map { f.item(.rename(from: $0, to: $1)) })
        try #require(run.entries.filter { $0.outcome == .done }.count == count)
        return (run, sources, destinations)
    }

    private func stored(_ e: SquaredAwayEngine, _ run: OperationRun) async throws -> OperationRun {
        try #require(try await e.undoer.recentRuns(limit: 10).first { $0.id == run.id })
    }

    /// Everything on disk that a preview could have changed: the folder tree, and every journal file
    /// except SQLite's shared-memory index, which the database library may touch when it only reads.
    private func observable(_ f: SafetyFixture) throws -> [String: SnapshotEntry] {
        try f.snapshot(f.base).filter { !$0.key.hasSuffix("-shm") }
    }

    /// Takes a preview, checks promise 3, runs undo, and checks promises 1 and 2. Returns both.
    @discardableResult
    private func previewThenUndo(_ f: SafetyFixture, _ e: SquaredAwayEngine, _ run: OperationRun,
                                 handing handed: OperationRun? = nil) async throws -> (UndoPreview, UndoReport) {
        let before = try await stored(e, run)
        // What undo reports on: done steps (it tries to put them back) and needs-recovery steps (it
        // lists them as skipped with a reason). The preview must cover both, so the two always agree.
        let undoable = before.entries.filter { $0.outcome == .done || $0.outcome == .needsRecovery }.map(\.id)
        let diskBefore = try observable(f)

        let preview = try await e.undoer.undoPreview(for: handed ?? run)
        #expect(try observable(f) == diskBefore, "asking for a preview changed the folder or the journal")
        #expect(try await stored(e, run).entries == before.entries, "asking for a preview changed the stored run")
        #expect(preview.runID == run.id)
        #expect(preview.entries.map(\.id) == Array(undoable.reversed()),
                "entries must be the stored run's undoable entries, last change first")
        #expect(Set(preview.blocked.keys).isSubset(of: Set(preview.entries.map(\.id))))
        #expect(preview.blocked.values.allSatisfy { !$0.isEmpty }, "every blocked entry needs a reason")

        let report = try await e.undoer.undo(run)
        let after = try await stored(e, run)
        let restoredIDs = Set(after.entries.filter { $0.outcome == .undone }.map(\.id))
            .subtracting(before.entries.filter { $0.outcome == .undone }.map(\.id))
        #expect(Set(preview.blocked.keys) == Set(report.skipped.map(\.id)),
                "preview said \(preview.blocked.count) blocked, undo skipped \(report.skipped.count): \(report.skipped.map { $0.message ?? "" })")
        #expect(Set(preview.entries.map(\.id)).subtracting(preview.blocked.keys) == restoredIDs,
                "the entries the preview did not block must be exactly the ones undo restored")
        #expect(report.restored == restoredIDs.count)
        return (preview, report)
    }

    @Test func aCleanRunPreviewsEveryChangeAsRestorable() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let (run, sources, _) = try await appliedRun(f, e)
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.entries.count == 3 && preview.blocked.isEmpty)
        #expect(report.restored == 3)
        for (i, source) in sources.enumerated() { #expect(try f.content(source) == "payload-\(i)") }
        await e.roots.stopAccessingAll()
    }

    @Test func aReoccupiedOriginalPlaceIsPreviewedAsBlocked() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let (run, sources, destinations) = try await appliedRun(f, e)
        _ = try f.file("item-1.txt", "new occupant")   // the user put something at an original place
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.blocked.count == 1 && report.restored == 2)
        #expect(try f.content(sources[1]) == "new occupant")
        #expect(try f.content(destinations[1]) == "payload-1")
        await e.roots.stopAccessingAll()
    }

    @Test func anItemTheUserMovedAgainIsPreviewedAsBlocked() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let (run, _, destinations) = try await appliedRun(f, e)
        let elsewhere = f.root.appendingPathComponent("user-moved.txt")
        try f.fm.moveItem(at: destinations[0], to: elsewhere)
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.blocked.count == 1 && report.restored == 2)
        #expect(try f.content(elsewhere) == "payload-0")
        await e.roots.stopAccessingAll()
    }

    @Test func aReplacementAtTheDestinationIsPreviewedAsBlocked() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let (run, sources, destinations) = try await appliedRun(f, e)
        let elsewhere = f.root.appendingPathComponent("user-moved.txt")
        try f.fm.moveItem(at: destinations[2], to: elsewhere)
        _ = try f.file(destinations[2].lastPathComponent, "unrelated replacement")
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.blocked.count == 1 && report.restored == 2)
        #expect(try f.content(destinations[2]) == "unrelated replacement")
        #expect(!f.exists(sources[2]))
        await e.roots.stopAccessingAll()
    }

    @Test func aRemovedFolderBlocksEveryChangeInThePreview() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let (run, _, destinations) = try await appliedRun(f, e)
        try await e.roots.removeRoot(f.root)
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.entries.count == 3 && preview.blocked.count == 3 && report.restored == 0)
        for (i, destination) in destinations.enumerated() { #expect(try f.content(destination) == "payload-\(i)") }
        await e.roots.stopAccessingAll()
    }

    @Test func afterAFullUndoThePreviewIsEmpty() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let (run, _, _) = try await appliedRun(f, e)
        _ = try await e.undoer.undo(run)
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.entries.isEmpty && preview.blocked.isEmpty && report.restored == 0)
        await e.roots.stopAccessingAll()
    }

    /// AS-024's root: the app once listed changes from its own copy of the run. The preview must
    /// answer from the stored run by id, whatever entries the caller hands in.
    @Test func thePreviewIgnoresTheCallersCopyOfTheRun() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let (run, _, _) = try await appliedRun(f, e)
        var emptied = run; emptied.entries = []
        var invented = run
        invented.entries = [OperationEntry(kind: "rename", fromPath: f.outside.path + "/never-existed",
                                           toPath: f.outside.path + "/never-existed-2", outcome: .done)]
        for handed in [emptied, invented] {
            let preview = try await e.undoer.undoPreview(for: handed)
            #expect(preview.entries.count == 3, "the preview listed \(preview.entries.count) entries from the caller's copy")
            #expect(preview.entries.allSatisfy { entry in run.entries.contains { $0.id == entry.id } })
        }
        try await previewThenUndo(f, e, run, handing: invented)
        await e.roots.stopAccessingAll()
    }

    /// A step the engine could not prove (needs recovery) is one undo leaves alone and reports. The
    /// preview must say so before the user confirms, not leave it out. The journal state is seeded
    /// with the engine's own log calls, as in RecoveryReliabilityTests; only fixture files are used.
    @Test func aNeedsRecoveryStepIsPreviewedAsBlockedWithAReason() async throws {
        let f = try SafetyFixture()
        let a = try f.file("a.txt", "A"); let b = try f.file("b.txt", "B")
        let a2 = f.root.appendingPathComponent("a-moved.txt"), b2 = f.root.appendingPathComponent("b-moved.txt")
        let originalA = try #require(FileIdentity.of(a.path)), originalB = try #require(FileIdentity.of(b.path))
        let log = OperationLog(supportDirectory: f.support)
        let runID = UUID(), idA = UUID(), idB = UUID()
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Preview with an uncertain step", entries: [
            OperationLog.Entry(id: idA, position: 0, kind: "rename", fromPath: a.path, toPath: a2.path, state: .pending, crossVolume: false),
            OperationLog.Entry(id: idB, position: 1, kind: "rename", fromPath: b.path, toPath: b2.path, state: .pending, crossVolume: false),
        ])
        try await log.markStarted(idA, original: originalA)
        try f.fm.moveItem(at: a, to: a2)     // the first step really happened
        try await log.finish(idA, .done, result: FileSnapshot.of(a2.path))
        try await log.markStarted(idB, original: originalB)
        try await log.finish(idB, .needsRecovery, message: "The engine could not confirm this step.")
        try await log.finishRun(runID, completion: .needsRecovery)

        let e = try await f.live()
        let run = try #require(try await e.undoer.recentRuns(limit: 5).first { $0.id == runID })
        try #require(run.entries.contains { $0.id == idB && $0.outcome == .needsRecovery },
                     "precondition: the second step is still needs-recovery when the engine reads the run")
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.entries.map(\.id) == [idB, idA])
        #expect(Set(preview.blocked.keys) == [idB])
        #expect(report.restored == 1)
        #expect(try f.content(a) == "A" && f.content(b) == "B")
        await e.roots.stopAccessingAll()
    }

    /// Undo works through a run last change first, so undoing one step can change what the next one
    /// finds. The preview looks at every step against the disk as it is now. These two tests make runs
    /// whose steps depend on each other and hold the preview to what undo then does. If the planner
    /// refuses to build such a run, the test says so and checks only that nothing was lost.
    @Test func aChainOfRenamesPreviewsAsUndoWillAct() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let a = try f.file("a.txt", "A"); let c = try f.file("c.txt", "C")
        let b = f.root.appendingPathComponent("b.txt")
        // Step 1 frees the name a.txt; step 2 puts another file there.
        let plan = try await e.planner.plan(manual: [.rename(from: a, to: b), .rename(from: c, to: a)], roots: [f.root])
        let run = try await e.applier.apply(plan, progress: { _ in })
        let done = run.entries.filter { $0.outcome == .done }.count
        print("UNDO-PREVIEW-NOTE chain: \(done) of \(run.entries.count) steps done; blocked at plan: \(plan.items.map(\.isBlocked))")
        guard done == 2 else {
            let contents = try f.fm.contentsOfDirectory(atPath: f.root.path).map { try f.content(f.root.appendingPathComponent($0)) }
            #expect(contents.sorted() == ["A", "C"])
            await e.roots.stopAccessingAll(); return
        }
        let (_, report) = try await previewThenUndo(f, e, run)
        #expect(report.restored == 2)
        #expect(try f.content(a) == "A" && f.content(c) == "C")
        await e.roots.stopAccessingAll()
    }

    @Test func aTagAndARenameOfTheSameFilePreviewAsUndoWillAct() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let a = try f.file("a.txt", "A")
        let b = f.root.appendingPathComponent("b.txt")
        let plan = try await e.planner.plan(manual: [.addTag(url: a, tag: "Preview"), .rename(from: a, to: b)], roots: [f.root])
        let run = try await e.applier.apply(plan, progress: { _ in })
        let done = run.entries.filter { $0.outcome == .done }.count
        print("UNDO-PREVIEW-NOTE tag+rename: \(done) of \(run.entries.count) steps done; blocked at plan: \(plan.items.map(\.isBlocked))")
        guard done == 2 else {
            let contents = try f.fm.contentsOfDirectory(atPath: f.root.path).map { try f.content(f.root.appendingPathComponent($0)) }
            #expect(contents == ["A"])
            await e.roots.stopAccessingAll(); return
        }
        // AS-025: before de02c94 the preview blocked the tag step and undo restored it.
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.blocked.isEmpty, "blocked: \(preview.blocked.values.sorted())")
        #expect(report.restored == 2)
        #expect(try f.content(a) == "A")
        await e.roots.stopAccessingAll()
    }

    /// The same dependency through ordinary rules: a folder and a folder inside it are both added, one
    /// rule tags a file in the inner folder and another renames the inner folder.
    @Test func aTaggedFileInsideARenamedFolderPreviewsAsUndoWillAct() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let docs = f.root.appendingPathComponent("Docs")
        try f.fm.createDirectory(at: docs, withIntermediateDirectories: false)
        let note = docs.appendingPathComponent("note.txt")
        try Data("N".utf8).write(to: note)
        do { try await e.roots.addRoot(docs) } catch {
            print("UNDO-PREVIEW-NOTE nested: the inner folder cannot be added (\(error.localizedDescription))")
            await e.roots.stopAccessingAll(); return
        }
        let rules = RuleSet(name: "Nested", rules: [
            Rule(name: "Tag notes", conditions: [.extensionIn(["txt"])], action: .addTag("Preview")),
            Rule(name: "Rename the folder", conditions: [.nameContains("Docs")], action: .rename(template: "{name}-renamed")),
        ])
        let plan = try await e.planner.plan(ruleSet: rules, roots: [docs, f.root])
        let run = try await e.applier.apply(plan, progress: { _ in })
        let done = run.entries.filter { $0.outcome == .done }
        print("UNDO-PREVIEW-NOTE nested: \(done.count) of \(run.entries.count) steps done: \(run.entries.map { "\($0.kind) \($0.outcome)" }); blocked at plan: \(plan.items.map(\.isBlocked))")
        guard done.count == 2 else { await e.roots.stopAccessingAll(); return }
        let (preview, report) = try await previewThenUndo(f, e, run)   // AS-025, as in the test above
        #expect(preview.blocked.isEmpty, "blocked: \(preview.blocked.values.sorted())")
        #expect(report.restored == 2)
        #expect(try f.content(note) == "N")
        await e.roots.stopAccessingAll()
    }

    /// The other side of AS-025's fix (chief, 07:45): a step may count on an earlier reversal only if
    /// that reversal is itself expected to happen. Here the reversal it depends on is blocked, so the
    /// dependent step must stay blocked too. A preview that carried the change forward anyway would
    /// promise more than undo does.
    @Test func aStepThatDependsOnABlockedReversalStaysBlocked() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let a = try f.file("a.txt", "A")
        let b = f.root.appendingPathComponent("b.txt")
        let plan = try await e.planner.plan(manual: [.addTag(url: a, tag: "Preview"), .rename(from: a, to: b)], roots: [f.root])
        let run = try await e.applier.apply(plan, progress: { _ in })
        try #require(run.entries.filter { $0.outcome == .done }.count == 2)
        _ = try f.file("a.txt", "someone else's file")   // the rename can no longer be reversed
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.blocked.count == 2, "blocked: \(preview.blocked.values.sorted())")
        #expect(report.restored == 0)
        #expect(try f.content(a) == "someone else's file" && f.content(b) == "A")
        await e.roots.stopAccessingAll()
    }

    @Test func aStepInsideAFolderWhoseRenameCannotBeReversedStaysBlocked() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let docs = f.root.appendingPathComponent("Docs")
        try f.fm.createDirectory(at: docs, withIntermediateDirectories: false)
        try Data("N".utf8).write(to: docs.appendingPathComponent("note.txt"))
        try await e.roots.addRoot(docs)
        let rules = RuleSet(name: "Nested", rules: [
            Rule(name: "Tag notes", conditions: [.extensionIn(["txt"])], action: .addTag("Preview")),
            Rule(name: "Rename the folder", conditions: [.nameContains("Docs")], action: .rename(template: "{name}-renamed")),
        ])
        let plan = try await e.planner.plan(ruleSet: rules, roots: [docs, f.root])
        let run = try await e.applier.apply(plan, progress: { _ in })
        try #require(run.entries.filter { $0.outcome == .done }.count == 2)
        // The user makes a new "Docs" with its own note.txt: the folder cannot go back, and the file
        // now at Docs/note.txt is not the one that was tagged.
        try f.fm.createDirectory(at: docs, withIntermediateDirectories: false)
        try Data("another note".utf8).write(to: docs.appendingPathComponent("note.txt"))
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.blocked.count == 2, "blocked: \(preview.blocked.values.sorted())")
        #expect(report.restored == 0)
        #expect(try f.content(docs.appendingPathComponent("note.txt")) == "another note")
        #expect(try f.content(f.root.appendingPathComponent("Docs-renamed/note.txt")) == "N")
        await e.roots.stopAccessingAll()
    }

    // MARK: Astra's review cases (2026-11-28 08:48), R1: can asking for a preview write anything?

    /// R1a: an engine that has never journaled anything is asked for a preview of a run it never held.
    /// The answer must be "no such run", and asking must not create the journal folder or database.
    @Test func aPreviewOnAnEngineWithNoJournalCreatesNothing() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let before = try observable(f)
        let unknown = OperationRun(ruleSetName: "never stored", entries: [])
        var thrown: Error?
        do { _ = try await e.undoer.undoPreview(for: unknown) } catch { thrown = error }
        #expect(thrown != nil, "a run the journal never held must not get a preview")
        let after = try observable(f)
        let added = Set(after.keys).subtracting(before.keys).sorted()
        print("UNDO-PREVIEW-NOTE R1a: journal files before the preview: \(before.keys.filter { $0.contains("Journal") }.sorted()); added by the preview: \(added); error: \(String(describing: thrown))")
        // AS-026: before a07ce18 the preview left a new Journal folder and database here.
        #expect(added.isEmpty, "asking for a preview created: \(added)")
        #expect(after == before, "asking for a preview changed files under the fixture")
        await e.roots.stopAccessingAll()
    }

    /// R1b: the journal file is damaged. A preview may fail, but it must not move the damaged file aside:
    /// that is a change, and the preview promises to change nothing.
    @Test func aPreviewDoesNotSetASideADamagedJournal() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let journal = f.support.appendingPathComponent("Journal", isDirectory: true)
        let database = journal.appendingPathComponent("operations.sqlite")
        try #require(!f.fm.fileExists(atPath: database.path), "precondition: the engine has not opened its journal yet")
        try f.fm.createDirectory(at: journal, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let garbage = Data("this is not a database, it is a damaged fixture journal".utf8)
        try garbage.write(to: database)
        try #require(chmod(database.path, 0o600) == 0)
        let before = try observable(f)
        var thrown: Error?
        do { _ = try await e.undoer.undoPreview(for: OperationRun(ruleSetName: "never stored", entries: [])) } catch { thrown = error }
        #expect(thrown != nil)
        let after = try observable(f)
        print("UNDO-PREVIEW-NOTE R1b: error: \(String(describing: thrown)); journal folder after: \(((try? f.fm.contentsOfDirectory(atPath: journal.path)) ?? []).sorted())")
        #expect((try? Data(contentsOf: database)) == garbage, "the damaged journal was moved or rewritten by a preview")
        #expect(after == before, "asking for a preview changed files under the fixture")
        await e.roots.stopAccessingAll()
    }

    /// AS-026 follow-up (Astra 09:27, chief 09:35): a VALID journal that is closed, not in write-ahead
    /// mode, and readable by the group (0640). A preview must read the stored run and leave the journal
    /// byte for byte, with its mode, and add no file next to it.
    @Test func aPreviewLeavesAnExistingJournalExactlyAsItIs() async throws {
        let f = try SafetyFixture()
        let a = try f.file("a.txt", "A")
        let a2 = f.root.appendingPathComponent("a-moved.txt")
        let runID = UUID(), entryID = UUID()
        do {   // seed one finished step with the engine's own log calls, then let that log go away
            let original = try #require(FileIdentity.of(a.path))
            let log = OperationLog(supportDirectory: f.support)
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "Existing journal", entries: [
                OperationLog.Entry(id: entryID, position: 0, kind: "rename", fromPath: a.path, toPath: a2.path, state: .pending, crossVolume: false)])
            try await log.markStarted(entryID, original: original)
            try f.fm.moveItem(at: a, to: a2)
            try await log.finish(entryID, .done, result: FileSnapshot.of(a2.path))
            try await log.finishRun(runID, completion: .completed)
        }
        let journal = f.support.appendingPathComponent("Journal", isDirectory: true)
        let database = journal.appendingPathComponent("operations.sqlite")
        var plain: OpaquePointer?
        try #require(sqlite3_open_v2(database.path, &plain, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        let switched = sqlite3_exec(plain, "PRAGMA journal_mode=DELETE", nil, nil, nil)
        sqlite3_close(plain)
        try #require(switched == SQLITE_OK, "precondition: the journal could be put into rollback-journal mode")
        try #require(!f.fm.fileExists(atPath: database.path + "-wal"), "precondition: the journal is closed, no -wal left")
        try #require(chmod(database.path, 0o640) == 0)
        let before = try f.snapshot(journal)

        let e = try await f.live()
        let preview = try await e.undoer.undoPreview(for: OperationRun(id: runID, ruleSetName: "caller's copy", entries: []))
        let after = try f.snapshot(journal)
        var st = stat(); _ = lstat(database.path, &st)
        print("UNDO-PREVIEW-NOTE AS-026 follow-up: entries \(preview.entries.count); journal folder before \(before.keys.sorted()), after \(after.keys.sorted()); mode after \(String(st.st_mode & 0o777, radix: 8))")
        #expect(preview.entries.map(\.id) == [entryID])
        // AS-026 follow-up: before 1850f30 the preview set the mode to 0600 and created a -wal file.
        #expect(after == before, "the journal folder changed: before \(before.keys.sorted()), after \(after.keys.sorted())")
        #expect(st.st_mode & 0o777 == 0o640, "the journal's mode was changed to \(String(st.st_mode & 0o777, radix: 8))")
        await e.roots.stopAccessingAll()
    }

    // MARK: Astra's review cases R2 to R4 (test-owned disk images; nothing reaches the owner's Trash)

    /// Journals one finished cross-volume step whose original is already back at `original` and whose
    /// verified copy is still at `copy` (the AS-012 checkpoint), using the engine's own log calls.
    private func seedCopyCleanupCheckpoint(_ f: SafetyFixture, original: URL, copy: URL) async throws {
        let originalID = try #require(FileIdentity.of(original.path))
        let copySnapshot = try #require(FileSnapshot.of(copy.path))
        let log = OperationLog(supportDirectory: f.support)
        let runID = UUID(), entryID = UUID()
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Copy cleanup checkpoint", entries: [
            OperationLog.Entry(id: entryID, position: 0, kind: "move", fromPath: original.path, toPath: copy.path,
                               state: .pending, crossVolume: false)])
        try await log.markStarted(entryID, original: originalID, crossVolume: true)
        try await log.recordCopy(entryID, copyInode: copySnapshot.fileID, device: copySnapshot.device, volume: copySnapshot.volume)   // since 85fd7ee a copy is proved by its volume's UUID and its inode
        try await log.finish(entryID, .done, result: copySnapshot)
        try await log.finishRun(runID, completion: .completed)
    }

    /// R2: the only thing left to undo is to trash the verified copy, and the copy is locked. A lock is
    /// visible in advance, so the preview must not promise this step; undo skips it (AS-012).
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aLockedCopyThatCannotBeCleanedUpIsNotPromised() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let original = try f.file("original", "contents")
        let copy = try f.file("copy-\(UUID().uuidString)", "contents")
        try await seedCopyCleanupCheckpoint(f, original: original, copy: copy)
        try #require(chflags(copy.path, UInt32(UF_IMMUTABLE)) == 0)
        defer { _ = chflags(copy.path, 0) }   // test fixture cleanup only
        let e = try await f.live()
        let run = try #require(try await e.undoer.lastRun())
        // AS-027: before a07ce18 the preview promised this step and undo skipped it.
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.blocked.count == 1, "blocked: \(preview.blocked.values.sorted())")
        #expect(report.restored == 0 && report.skipped.count == 1)
        #expect(try f.content(original) == "contents" && f.content(copy) == "contents")
        await e.roots.stopAccessingAll()
    }

    /// R3: the verified copy sits in a folder that was added and has since been removed. Undo may not
    /// act there any more: the copy must be left alone and the step reported, like any other removed folder.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCopyInARemovedFolderIsLeftAlone() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let original = try f.file("original", "contents")
        let other = f.base.appendingPathComponent("other-root", isDirectory: true)
        try f.fm.createDirectory(at: other, withIntermediateDirectories: false)
        let copy = other.appendingPathComponent("copy-\(UUID().uuidString)")
        try Data("contents".utf8).write(to: copy)
        try await seedCopyCleanupCheckpoint(f, original: original, copy: copy)
        let e = try await f.live()
        try await e.roots.addRoot(other)
        try await e.roots.removeRoot(other)
        let run = try #require(try await e.undoer.lastRun())
        let preview = try await e.undoer.undoPreview(for: run)
        let report = try await e.undoer.undo(run)
        let stillThere = f.fm.fileExists(atPath: copy.path)
        print("UNDO-PREVIEW-NOTE R3: preview blocked \(preview.blocked.count), undo restored \(report.restored), skipped \(report.skipped.count) \(report.skipped.map { $0.message ?? "" }); copy still in the removed folder: \(stillThere)")
        // AS-028: before a07ce18 undo sent the copy to the Trash although its folder was no longer added.
        #expect(stillThere, "undo sent a file to the Trash from a folder that is no longer added")
        #expect(report.restored == 0 && report.skipped.count == 1)
        #expect(preview.blocked.count == 1)
        #expect(Set(preview.blocked.keys) == Set(report.skipped.map(\.id)))
        #expect(try f.content(original) == "contents")
        #expect((try? String(contentsOf: copy, encoding: .utf8)) == "contents")
        await e.roots.stopAccessingAll()
    }

    /// AS-028 on the ordinary path: a real cross-volume move (original in its volume's Trash, verified copy
    /// on the other volume), then the folder holding the copy is removed. Whatever undo does with the
    /// original, the copy in the removed folder must be left alone, and the preview must say what undo does.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func afterACrossVolumeMoveACopyInARemovedFolderIsLeftAlone() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let (image, destinationRoot) = try secondVolume()
        defer { image.detach() }
        let source = try f.file("moved-\(UUID().uuidString).txt", "one of two places")
        try await e.roots.addRoot(destinationRoot)
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let plan = try await e.planner.plan(manual: [.move(from: source, to: destination)], roots: [f.root, destinationRoot])
        let run = try await e.applier.apply(plan, progress: { _ in })
        let entry = try #require(run.entries.first { $0.outcome == .done })
        try #require(volume.owns(try #require(entry.sourceTrashPath)))
        try await e.roots.removeRoot(destinationRoot)

        // AS-028: before a07ce18 undo restored the original and then trashed the copy in the removed folder.
        // Chief's decision (09:25): the whole step is blocked; the copy stays where the run put it, the
        // original stays in its volume's Trash, and the sentence says where both are.
        let (preview, report) = try await previewThenUndo(f, e, run)
        let atSource = try? f.content(source), atCopy = try? String(contentsOf: destination, encoding: .utf8)
        let inTrash = try? String(contentsOfFile: try #require(entry.sourceTrashPath), encoding: .utf8)
        print("UNDO-PREVIEW-NOTE AS-028 ordinary path: undo restored \(report.restored), skipped \(report.skipped.map { $0.message ?? "" }); original back: \(atSource != nil), original still in the Trash: \(inTrash != nil), copy still in the removed folder: \(atCopy != nil)")
        #expect(preview.blocked.count == 1 && report.restored == 0 && report.skipped.count == 1)
        #expect(atCopy == "one of two places", "undo touched the copy in a folder that is no longer added")
        #expect(inTrash == "one of two places", "the original must stay intact in its volume's Trash")
        #expect(atSource == nil, "a blocked step must not move the original")
        #expect(report.skipped.first?.message?.contains(destination.lastPathComponent) == true, "the reason must say where the copy is")

        // Adding the folder again lets the same undo finish.
        try await e.roots.addRoot(destinationRoot)
        let again = try await e.undoer.undo(run)
        #expect(again.restored == 1)
        #expect(try f.content(source) == "one of two places")
        #expect(!f.fm.fileExists(atPath: destination.path))
        await e.roots.stopAccessingAll()
    }

    /// R4: a link whose target does not exist was moved to another volume; its original is gone from the
    /// Trash, so undo has to copy the link back. Copying a link never needs its target, so neither the
    /// preview nor undo may refuse because the target cannot be read.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aDanglingLinkIsCopiedBackAcrossVolumes() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let (image, destinationRoot) = try secondVolume()
        defer { image.detach() }
        let link = f.root.appendingPathComponent("link-\(UUID().uuidString)")
        try f.fm.createSymbolicLink(atPath: link.path, withDestinationPath: "no-such-target-in-this-fixture")
        try await e.roots.addRoot(destinationRoot)
        let destination = destinationRoot.appendingPathComponent(link.lastPathComponent)
        let plan = try await e.planner.plan(manual: [.move(from: link, to: destination)], roots: [f.root, destinationRoot])
        let run = try await e.applier.apply(plan, progress: { _ in })
        guard let entry = run.entries.first(where: { $0.outcome == .done }) else {
            print("UNDO-PREVIEW-NOTE R4: the engine did not move the dangling link (\(run.entries.map { "\($0.outcome) \($0.message ?? "")" })); blocked at plan: \(plan.items.map(\.isBlocked))")
            await e.roots.stopAccessingAll(); return
        }
        let trashed = try #require(entry.sourceTrashPath)
        // The folder is checked, not the item: the item is a dangling link and cannot be resolved.
        try #require(volume.owns((trashed as NSString).deletingLastPathComponent), "trashed outside the test volume: \(trashed)")
        // Take the original out of the Trash into the fixture's own holding folder (same volume).
        try f.fm.moveItem(atPath: trashed, toPath: f.outside.appendingPathComponent("held-original").path)
        let preview = try await e.undoer.undoPreview(for: run)
        let report = try await e.undoer.undo(run)
        let back = try? f.fm.destinationOfSymbolicLink(atPath: link.path)
        print("UNDO-PREVIEW-NOTE R4: preview blocked \(preview.blocked.count) \(preview.blocked.values.sorted()), undo restored \(report.restored), skipped: \(report.skipped.map { $0.message ?? "" }); link back at its place: \(back ?? "no")")
        // AS-029: between 64e523c and a07ce18 the check asked read access through the link and refused.
        #expect(report.restored == 1, "undo refused to copy a link back: \(report.skipped.map { $0.message ?? "" })")
        #expect(preview.blocked.isEmpty)
        #expect(back == "no-such-target-in-this-fixture")
        // Proof that the refusal is the check's and not the system's: the mover itself, without that
        // check (as apply uses it), copies the same link back. Skipped once undo does it.
        if report.restored == 0 {
            let mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
            _ = try await moveAsApply(mover, from: destination, to: link, expected: try #require(FileIdentity.of(destination.path)))
            #expect((try? f.fm.destinationOfSymbolicLink(atPath: link.path)) == "no-such-target-in-this-fixture",
                    "the mover could not copy the link back either")
        }
        await e.roots.stopAccessingAll()
    }

    // MARK: The Trash and a second volume (test-owned disk images; nothing reaches the owner's Trash)

    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aTrashedItemPreviewsAsUndoWillAct() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let kept = try f.file("kept-\(UUID().uuidString).txt", "back again")
        let blockedOne = try f.file("blocked-\(UUID().uuidString).txt", "stays in the Trash")
        let emptied = try f.file("emptied-\(UUID().uuidString).txt", "gone")
        let plan = try await e.planner.plan(manual: [.trash(url: kept), .trash(url: blockedOne), .trash(url: emptied)], roots: [f.root])
        let run = try await e.applier.apply(plan, progress: { _ in })
        let done = run.entries.filter { $0.outcome == .done }
        try #require(done.count == 3)
        for entry in done { try #require(volume.owns(try #require(entry.toPath)), "trashed outside the test volume: \(entry.toPath ?? "")") }
        _ = try f.file(blockedOne.lastPathComponent, "new occupant")          // its place is taken
        let emptiedEntry = try #require(done.first { $0.fromPath.hasSuffix(emptied.lastPathComponent) })
        try f.fm.removeItem(atPath: try #require(emptiedEntry.toPath))        // "Empty Trash" for this one fixture file
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.entries.count == 3 && preview.blocked.count == 2, "blocked: \(preview.blocked.values.sorted())")
        #expect(report.restored == 1)
        #expect(try f.content(kept) == "back again")
        #expect(try f.content(blockedOne) == "new occupant")
        #expect(!f.exists(emptied))
        await e.roots.stopAccessingAll()
    }

    /// The documented limit (chief, 08:10 and 08:25): the engine does not ask in advance whether the Trash
    /// folder lets an item out, so the preview may promise a Trash restore that the system then refuses.
    /// What must hold then is the file-safety part: undo skips the step and says why, the item stays in the
    /// Trash with its bytes, and nothing appears at the original place. The preview's answer is printed,
    /// not judged. Own disk image, so the read-only Trash folder cannot disturb another test.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aTrashThatWillNotLetGoLeavesTheItemSafeAndSaysWhy() async throws {
        let image = try SafetyDiskImage(megabytes: 64); defer { image.detach() }
        let f = try SafetyFixture(on: image); let e = try await f.live()
        let file = try f.file("held-\(UUID().uuidString).txt", "still in the Trash")
        let plan = try await e.planner.plan(manual: [.trash(url: file)], roots: [f.root])
        let run = try await e.applier.apply(plan, progress: { _ in })
        let entry = try #require(run.entries.first { $0.outcome == .done })
        let trashed = try #require(entry.toPath)
        try #require(image.owns(trashed), "trashed outside the test volume: \(trashed)")
        let trashFolder = (trashed as NSString).deletingLastPathComponent
        var before = stat()
        try #require(lstat(trashFolder, &before) == 0)
        try #require(chmod(trashFolder, 0o555) == 0)
        defer { _ = chmod(trashFolder, before.st_mode & 0o7777) }   // test fixture cleanup only

        let preview = try await e.undoer.undoPreview(for: run)
        let report = try await e.undoer.undo(run)
        print("UNDO-PREVIEW-NOTE read-only Trash: preview blocked \(preview.blocked.count) (\(preview.blocked.values.sorted())), undo restored \(report.restored), skipped: \(report.skipped.map { $0.message ?? "" })")
        #expect(report.restored == 0 && report.skipped.count == 1)
        #expect(report.skipped.first?.message?.isEmpty == false, "a skipped step must say why")
        #expect(!f.exists(file), "nothing may appear at the original place")
        #expect(try String(contentsOfFile: trashed, encoding: .utf8) == "still in the Trash")

        // Once the Trash lets go again, the same undo finishes.
        try #require(chmod(trashFolder, before.st_mode & 0o7777) == 0)
        let again = try await e.undoer.undo(run)
        #expect(again.restored == 1)
        #expect(try f.content(file) == "still in the Trash")
        await e.roots.stopAccessingAll()
    }

    private func secondVolume() throws -> (SafetyDiskImage, URL) {
        let image = try SafetyDiskImage(megabytes: 64)
        let root = image.mount.appendingPathComponent("SquaredAwaySafety-preview-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return (image, URL(fileURLWithPath: root.resolvingSymlinksInPath().path, isDirectory: true))
    }

    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCrossVolumeMovePreviewsAsUndoWillAct() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let (image, destinationRoot) = try secondVolume()
        defer { image.detach() }
        let source = try f.file("cross-\(UUID().uuidString).txt", "across and back")
        try await e.roots.addRoot(destinationRoot)
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let plan = try await e.planner.plan(manual: [.move(from: source, to: destination)], roots: [f.root, destinationRoot])
        let run = try await e.applier.apply(plan, progress: { _ in })
        let entry = try #require(run.entries.first { $0.outcome == .done })
        try #require(volume.owns(try #require(entry.sourceTrashPath)))
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.entries.count == 1 && preview.blocked.isEmpty, "blocked: \(preview.blocked.values.sorted())")
        #expect(report.restored == 1)
        #expect(try f.content(source) == "across and back")
        #expect(!f.fm.fileExists(atPath: destination.path))
        await e.roots.stopAccessingAll()
    }

    /// The original is gone from the Trash, so only the copy is left. Whatever undo then does (bring the
    /// copy back, or leave it alone), the preview must have said the same, and the bytes must exist once.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCrossVolumeMoveWithAnEmptiedTrashPreviewsAsUndoWillAct() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let e = try await f.live()
        let (image, destinationRoot) = try secondVolume()
        defer { image.detach() }
        let source = try f.file("emptied-\(UUID().uuidString).txt", "only copy left")
        try await e.roots.addRoot(destinationRoot)
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let plan = try await e.planner.plan(manual: [.move(from: source, to: destination)], roots: [f.root, destinationRoot])
        let run = try await e.applier.apply(plan, progress: { _ in })
        let entry = try #require(run.entries.first { $0.outcome == .done })
        let trash = try #require(entry.sourceTrashPath)
        try #require(volume.owns(trash))
        try f.fm.removeItem(atPath: trash)
        let (preview, report) = try await previewThenUndo(f, e, run)
        print("UNDO-PREVIEW-NOTE cross-volume, Trash emptied: preview blocked \(preview.blocked.count), undo restored \(report.restored)")
        let atSource = try? f.content(source), atDestination = try? String(contentsOf: destination, encoding: .utf8)
        #expect([atSource, atDestination].compactMap { $0 } == ["only copy left"], "the bytes must exist exactly once")
        await e.roots.stopAccessingAll()
    }

    @Test func stepsThatWereSkippedAtApplyAreNotInThePreview() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let a = try f.file("a.txt", "A"); let b = try f.file("b.txt", "B")
        _ = try f.file("taken.txt", "already here")
        let run = try await f.apply(e, [f.item(.rename(from: a, to: f.root.appendingPathComponent("a-moved.txt"))),
                                         f.item(.rename(from: b, to: f.root.appendingPathComponent("taken.txt")))])
        try #require(run.entries.filter { $0.outcome == .done }.count == 1)
        let (preview, report) = try await previewThenUndo(f, e, run)
        #expect(preview.entries.count == 1 && preview.blocked.isEmpty && report.restored == 1)
        #expect(try f.content(b) == "B")
        await e.roots.stopAccessingAll()
    }
}
