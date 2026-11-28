import Darwin
import Foundation
import SQLite3
import Testing
@testable import SquaredAwayCore

/// Astra's R11 (2026-11-28 09:26): "Check Again" looks at every unproven step once, then settles them
/// one journal write at a time. If the item at a step's destination is swapped for another file while
/// an earlier write is in progress, the later write must not record that other file as "the item this
/// step moved": undo trusts that record and would move a file the run never touched.
///
/// There is no hook inside `checkAgain`, so the earlier write is held up the way a second copy of the app
/// would hold it: another connection takes the journal's write lock for a moment. A FAILURE of this test
/// is proof. A pass means either the engine re-proves the item or the window was not hit; the printed
/// note says how long the call waited, and the result must be reported with that limit.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct CheckAgainSafetyTests {
    private final class WriteLock {
        private var db: OpaquePointer?
        init?(_ path: String) {
            guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
                  sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { sqlite3_close(db); db = nil; return nil }
        }
        func release() { sqlite3_exec(db, "ROLLBACK", nil, nil, nil); sqlite3_close(db); db = nil }
    }

    /// Astra's AC2 (2026-11-28 10:07): undo sends a folder the run created back to the Trash only if it
    /// is empty. "Empty" must still be true at the moment of the Trash call. Here a file appears in the
    /// folder while undo is asking for the current added folders; the folder and the file must stay.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCreatedFolderThatIsNoLongerEmptyIsNotTrashedByUndo() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let made = f.root.appendingPathComponent("MadeByTheRun", isDirectory: true)
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let source = try f.file("a.txt", "A")
        let moved = made.appendingPathComponent("a.txt")
        let late = made.appendingPathComponent("arrived-late.txt")
        let runID = UUID(), step = UUID()
        let log = OperationLog(supportDirectory: f.support)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "A run that made a folder", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path, toPath: moved.path, state: .pending, crossVolume: false)])
        try await log.recordCreatedFolder(run: runID, path: made.path, identity: try #require(FileIdentity.of(made.path)))
        try await log.markStarted(step, original: try #require(FileIdentity.of(source.path)))
        try f.fm.moveItem(at: source, to: moved)
        try await log.finish(step, .done, result: FileSnapshot.of(moved.path))
        try await log.finishRun(runID, completion: .completed)

        let root = f.root
        let asked = Mutex<Int>(0)
        // Each time undo asks which folders are added: if the folder has just become empty, a file arrives.
        let undoer = OperationUndoer(log: log, grantedRoots: {
            asked.set(asked.get() + 1)
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: made.path)) ?? ["?"]
            if contents.isEmpty { try? Data("arrived while undo was asking".utf8).write(to: late) }
            return [root]
        })
        let run = try #require(try await undoer.lastRun())
        let report = try await undoer.undo(run)
        let folderStill = f.fm.fileExists(atPath: made.path)
        let lateNow = try? String(contentsOf: late, encoding: .utf8)
        print("CHECK-AGAIN-NOTE AC2: undo restored \(report.restored), removed folders \(report.removedFolders.count); grants asked \(asked.get()) times; folder still there: \(folderStill); late file: \(lateNow ?? "gone")")
        #expect(report.restored == 1)
        #expect(try f.content(source) == "A")
        #expect(lateNow == nil || folderStill, "a file that arrived in the folder went to the Trash with it")
        if lateNow != nil || !folderStill { #expect(folderStill && lateNow != nil, "the folder was trashed although it was no longer empty") }
    }

    /// AS-035 (Astra's R9): undo removes a folder the run created only with authority that is current at
    /// that moment. Here the added folder is dropped as soon as the created folder has become empty, i.e.
    /// after the file went back and before the cleanup. The created folder must stay.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCreatedFolderIsNotTrashedOnceItsRootIsRemoved() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let made = f.root.appendingPathComponent("MadeByTheRun", isDirectory: true)
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let source = try f.file("a.txt", "A")
        let moved = made.appendingPathComponent("a.txt")
        let runID = UUID(), step = UUID()
        let log = OperationLog(supportDirectory: f.support)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "A run that made a folder", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path, toPath: moved.path, state: .pending, crossVolume: false)])
        try await log.recordCreatedFolder(run: runID, path: made.path, identity: try #require(FileIdentity.of(made.path)))
        try await log.markStarted(step, original: try #require(FileIdentity.of(source.path)))
        try f.fm.moveItem(at: source, to: moved)
        try await log.finish(step, .done, result: FileSnapshot.of(moved.path))
        try await log.finishRun(runID, completion: .completed)

        let root = f.root
        let emptyReads = Mutex<Int>(0)
        let undoer = OperationUndoer(log: log, grantedRoots: {
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: made.path)) ?? ["?"]
            guard contents.isEmpty else { return [root] }
            emptyReads.set(emptyReads.get() + 1)
            return []   // the folder has just been removed from the app
        })
        let run = try #require(try await undoer.lastRun())
        let report = try await undoer.undo(run)
        let folderStill = f.fm.fileExists(atPath: made.path)
        print("CHECK-AGAIN-NOTE AS-035: undo restored \(report.restored), removed folders \(report.removedFolders); grants read with the folder empty \(emptyReads.get()) times; created folder still there: \(folderStill)")
        #expect(report.restored == 1 && (try? f.content(source)) == "A")
        #expect(emptyReads.get() >= 1, "precondition: undo asked for the added folders after the created folder became empty")
        #expect(folderStill, "undo sent a created folder to the Trash after its root was removed")
        #expect(report.removedFolders.isEmpty)
    }

    /// Astra's AC6 (2026-11-28 13:57): Check Again settles its items one journal write at a time but reads
    /// the added folders once for the whole batch. Here the second item's folder is removed from the app
    /// while the first write waits; the second item must then stay uncertain ("add that folder again"),
    /// not be recorded as done in a folder that is no longer added.
    @Test func checkAgainDoesNotSettleAnItemWhoseFolderWasRemovedMeanwhile() async throws {
        let f = try SafetyFixture()
        let second = f.base.appendingPathComponent("second-root", isDirectory: true)
        try f.fm.createDirectory(at: second, withIntermediateDirectories: false)
        let a = try f.file("a.txt", "A"), a2 = f.root.appendingPathComponent("a-moved.txt")
        let b = second.appendingPathComponent("b.txt"), b2 = second.appendingPathComponent("b-moved.txt")
        try Data("B".utf8).write(to: b)
        let runID = UUID(), stepA = UUID(), stepB = UUID()
        let log = OperationLog(supportDirectory: f.support)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Two unproven steps in two folders", entries: [
            OperationLog.Entry(id: stepA, position: 0, kind: "rename", fromPath: a.path, toPath: a2.path, state: .pending, crossVolume: false),
            OperationLog.Entry(id: stepB, position: 1, kind: "rename", fromPath: b.path, toPath: b2.path, state: .pending, crossVolume: false),
        ])
        try await log.markStarted(stepA, original: try #require(FileIdentity.of(a.path)))
        try f.fm.moveItem(at: a, to: a2)
        try await log.finish(stepA, .needsRecovery, message: "The engine could not confirm this step.")
        try await log.markStarted(stepB, original: try #require(FileIdentity.of(b.path)))
        try f.fm.moveItem(at: b, to: b2)
        try await log.finish(stepB, .needsRecovery, message: "The engine could not confirm this step.")
        try await log.finishRun(runID, completion: .needsRecovery)

        let root = f.root
        let added = Mutex<[URL]>([root, second])
        let undoer = OperationUndoer(log: log, grantedRoots: { added.get() })
        let run = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        try #require(run.entries.filter { $0.outcome == .needsRecovery }.count == 2)

        let database = f.support.appendingPathComponent("Journal/operations.sqlite").path
        let lock = try #require(WriteLock(database), "precondition: the journal's write lock could be taken")
        let began = Date()
        async let checked = undoer.checkAgain(run)
        try await Task.sleep(nanoseconds: 600_000_000)
        added.set([root])          // the second folder is removed from the app while the first write waits
        lock.release()
        let report = try await checked
        let waited = Date().timeIntervalSince(began)

        let stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        let outcomeA = stored.entries.first { $0.id == stepA }?.outcome, outcomeB = stored.entries.first { $0.id == stepB }?.outcome
        let itemB = report.items.first { $0.id == stepB }
        print("CHECK-AGAIN-NOTE AC6: the call took \(String(format: "%.2f", waited)) s (lock held 0.6 s); step A is \(String(describing: outcomeA)), step B is \(String(describing: outcomeB)); B in the report: \(itemB?.explanation ?? "not listed")")
        #expect(outcomeA == .done, "the first item, in a folder that is still added, should be settled")
        withKnownIssue("AC6: Check Again settles an item whose folder was removed during the batch") {
            #expect(outcomeB == .needsRecovery, "an item in a folder that is no longer added was recorded as \(String(describing: outcomeB))")
        }
        #expect((try? String(contentsOf: b2, encoding: .utf8)) == "B", "no file may be touched by Check Again")
    }

    @Test func checkAgainDoesNotVouchForAFileThatReplacedTheItem() async throws {
        let f = try SafetyFixture()
        let a = try f.file("a.txt", "A"), b = try f.file("b.txt", "B")
        let a2 = f.root.appendingPathComponent("a-moved.txt"), b2 = f.root.appendingPathComponent("b-moved.txt")
        let runID = UUID(), stepA = UUID(), stepB = UUID()
        do {   // two steps that really happened but that the journal could not prove
            let log = OperationLog(supportDirectory: f.support)
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "Two unproven steps", entries: [
                OperationLog.Entry(id: stepA, position: 0, kind: "rename", fromPath: a.path, toPath: a2.path, state: .pending, crossVolume: false),
                OperationLog.Entry(id: stepB, position: 1, kind: "rename", fromPath: b.path, toPath: b2.path, state: .pending, crossVolume: false),
            ])
            try await log.markStarted(stepA, original: try #require(FileIdentity.of(a.path)))
            try f.fm.moveItem(at: a, to: a2)
            try await log.finish(stepA, .needsRecovery, message: "The engine could not confirm this step.")
            try await log.markStarted(stepB, original: try #require(FileIdentity.of(b.path)))
            try f.fm.moveItem(at: b, to: b2)
            try await log.finish(stepB, .needsRecovery, message: "The engine could not confirm this step.")
            try await log.finishRun(runID, completion: .needsRecovery)
        }
        let e = try await f.live()
        let run = try #require(try await e.undoer.recentRuns(limit: 5).first { $0.id == runID })
        try #require(run.entries.filter { $0.outcome == .needsRecovery }.count == 2)

        let database = f.support.appendingPathComponent("Journal/operations.sqlite").path
        let parked = f.outside.appendingPathComponent("b-parked.txt")
        let lock = try #require(WriteLock(database), "precondition: the journal's write lock could be taken")
        let began = Date()
        async let checked = e.undoer.checkAgain(run)
        try await Task.sleep(nanoseconds: 600_000_000)
        // While the first settling write waits: the second item is taken away and another file put there.
        try f.fm.moveItem(at: b2, to: parked)
        try Data("REPLACEMENT".utf8).write(to: b2)
        lock.release()
        let report = try await checked
        let waited = Date().timeIntervalSince(began)

        let stored = try #require(try await e.undoer.recentRuns(limit: 5).first { $0.id == runID })
        let outcomeB = stored.entries.first { $0.id == stepB }?.outcome
        print("CHECK-AGAIN-NOTE: the call took \(String(format: "%.2f", waited)) s (lock held 0.6 s); step B is now \(String(describing: outcomeB)); still unproven in the report: \(report.items.map(\.id).contains(stepB))")
        #expect(outcomeB != .done, "Check Again recorded a file that replaced the item as the item this step moved")

        _ = try? await e.undoer.undo(stored)
        #expect((try? String(contentsOf: b2, encoding: .utf8)) == "REPLACEMENT", "undo moved a file the run never touched")
        #expect((try? f.content(b)) == nil, "the replacement was put at the original place")
        #expect((try? String(contentsOf: parked, encoding: .utf8)) == "B")
        await e.roots.stopAccessingAll()
    }
}
