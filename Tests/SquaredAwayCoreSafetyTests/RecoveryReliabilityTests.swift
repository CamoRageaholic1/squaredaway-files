import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// Correctness at persisted interruption boundaries. Every path belongs to this invocation's
/// disposable fixture. Seeded journal states model exact checkpoints, not a simulated disk failure.
@Suite(.serialized)
struct RecoveryReliabilityTests {
    @Test func copyCleanupFailureIsReportedInsteadOfCompletingUndo() async throws {
        let f = try SafetyFixture()
        let originalURL = try f.file("original", "contents")
        let copy = try f.file("copy-\(UUID().uuidString)", "contents")
        let original = try #require(FileIdentity.of(originalURL.path))
        let copySnapshot = try #require(FileSnapshot.of(copy.path))
        let log = OperationLog(supportDirectory: f.support)
        let runID = UUID(), entryID = UUID()
        let entry = OperationLog.Entry(id: entryID, position: 0, kind: "move", fromPath: originalURL.path,
            toPath: copy.path, state: .pending, crossVolume: false)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Copy cleanup checkpoint", entries: [entry])
        try await log.markStarted(entryID, original: original, crossVolume: true)
        try await log.recordCopy(entryID, copyInode: copySnapshot.fileID, device: copySnapshot.device, volume: copySnapshot.volume)   // since 85fd7ee a copy is proved by its volume's UUID and its inode
        try await log.finish(entryID, .done, result: copySnapshot)
        try await log.finishRun(runID, completion: .completed)
        // Model a verified copy whose original never left, then an ordinary locked-file failure
        // during undo cleanup. Only this disposable copy gets the immutable flag, cleared on exit.
        try #require(chflags(copy.path, UInt32(UF_IMMUTABLE)) == 0)
        defer { _ = chflags(copy.path, 0) }
        let engine = try await f.live()
        let run = try #require(try await engine.undoer.lastRun())
        let report = try await engine.undoer.undo(run)
        #expect(f.exists(copy), "locked fixture copy must remain")
        #expect(report.restored == 0 && report.skipped.count == 1,
                "failed copy cleanup must be visible and retryable")
        let persisted = try #require(try await engine.undoer.lastRun())
        #expect(!persisted.isUndone)
        #expect(try f.content(originalURL) == "contents" && f.content(copy) == "contents")
    }

    /// AS-012 follow-up: after the lock is lifted, a second undo finishes only the outstanding copy
    /// cleanup. The original is not moved again (same inode, same bytes) and the run becomes undone.
    /// Runs on the test-owned disk image so the copy's Trash step never reaches ~/.Trash.
    /// A verified copy recorded by an OLDER journal has no volume number. Since bc8fc33 such a record
    /// proves nothing, so undo leaves both files alone and says why. This is by design. What it means for
    /// a user: a move to another volume made before that version cannot be undone by the app afterwards.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCopyRecordedWithoutItsVolumeIsLeftAloneByUndo() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let originalURL = try f.file("original", "contents")
        let copy = try f.file("copy-\(UUID().uuidString)", "contents")
        let original = try #require(FileIdentity.of(originalURL.path))
        let copySnapshot = try #require(FileSnapshot.of(copy.path))
        let log = OperationLog(supportDirectory: f.support)
        let runID = UUID(), entryID = UUID()
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Copy recorded by an older journal", entries: [
            OperationLog.Entry(id: entryID, position: 0, kind: "move", fromPath: originalURL.path, toPath: copy.path, state: .pending, crossVolume: false)])
        try await log.markStarted(entryID, original: original, crossVolume: true)
        try await log.recordCopy(entryID, copyInode: copySnapshot.fileID)   // no volume: what schema 3 and older wrote
        try await log.finish(entryID, .done, result: copySnapshot)
        try await log.finishRun(runID, completion: .completed)
        let engine = try await f.live()
        let report = try await engine.undoer.undo(try #require(try await engine.undoer.lastRun()))
        print("RECOVERY-NOTE older copy record: undo restored \(report.restored), skipped \(report.skipped.map { $0.message ?? "" })")
        #expect(report.restored == 0 && report.skipped.count == 1, "a copy that cannot be proven must be left alone")
        // AS-043: before fa75120 the sentence was "The record of where this item went does not match the item it was".
        #expect(report.skipped.first?.message?.contains("older version") == true, "the step must give the true reason: an older record")
        #expect(f.exists(copy) && (try? f.content(copy)) == "contents", "the copy must be untouched")
        #expect(try f.content(originalURL) == "contents")
        #expect(FileIdentity.of(originalURL.path)?.isSameItem(original) == true)
        await engine.roots.stopAccessingAll()
    }

    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func copyCleanupRetryAfterUnlockFinishesWithoutRepeatingRestore() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let originalURL = try f.file("original", "contents")
        let copy = try f.file("copy-\(UUID().uuidString)", "contents")
        let original = try #require(FileIdentity.of(originalURL.path))
        let copySnapshot = try #require(FileSnapshot.of(copy.path))
        let log = OperationLog(supportDirectory: f.support)
        let runID = UUID(), entryID = UUID()
        let entry = OperationLog.Entry(id: entryID, position: 0, kind: "move", fromPath: originalURL.path,
            toPath: copy.path, state: .pending, crossVolume: false)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Copy cleanup retry", entries: [entry])
        try await log.markStarted(entryID, original: original, crossVolume: true)
        try await log.recordCopy(entryID, copyInode: copySnapshot.fileID, device: copySnapshot.device, volume: copySnapshot.volume)   // since 85fd7ee a copy is proved by its volume's UUID and its inode
        try await log.finish(entryID, .done, result: copySnapshot)
        try await log.finishRun(runID, completion: .completed)
        try #require(chflags(copy.path, UInt32(UF_IMMUTABLE)) == 0)
        var locked = true
        defer { if locked { _ = chflags(copy.path, 0) } }
        let engine = try await f.live()
        let first = try await engine.undoer.undo(try #require(try await engine.undoer.lastRun()))
        try #require(first.skipped.count == 1, "precondition: the locked cleanup is reported (AS-012)")
        try #require(chflags(copy.path, 0) == 0); locked = false
        let retry = try await engine.undoer.undo(try #require(try await engine.undoer.lastRun()))
        #expect(retry.skipped.isEmpty, "retry after unlocking must finish: \(retry.skipped)")
        #expect(!f.exists(copy), "the verified copy must be gone from the destination after the retry")
        let after = try #require(FileIdentity.of(originalURL.path))
        #expect(after.isSameItem(original), "the original must not be moved or replaced by the retry")
        #expect(try f.content(originalURL) == "contents")
        #expect(try #require(try await engine.undoer.lastRun()).isUndone)
        await engine.roots.stopAccessingAll()
    }

    @Test func interruptedCaseRenameRestoresFromRecordedTemporaryName() async throws {
        let f = try SafetyFixture()
        let source = try f.file("Report.txt", "contents")
        let destination = f.root.appendingPathComponent("report.txt")
        let temporary = f.root.appendingPathComponent(".squaredaway-rename-checkpoint-\(UUID().uuidString)")
        let original = try #require(FileIdentity.of(source.path))
        let log = OperationLog(supportDirectory: f.support)
        let runID = UUID(), entryID = UUID()
        let entry = OperationLog.Entry(id: entryID, position: 0, kind: "rename", fromPath: source.path,
            toPath: destination.path, state: .pending, crossVolume: false)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Case rename checkpoint", entries: [entry])
        try await log.markStarted(entryID, original: original, tempPath: temporary.path)
        try f.fm.moveItem(at: source, to: temporary)
        let engine = try await f.live()
        let recovered = try #require(try await engine.undoer.lastRun())
        #expect(recovered.entries.first?.outcome == .done)
        #expect(recovered.entries.first?.toPath == temporary.path)
        let report = try await engine.undoer.undo(recovered)
        #expect(report.restored == 1 && report.skipped.isEmpty)
        #expect(try f.content(source) == "contents")
        #expect(!f.exists(temporary))
        #expect(FileIdentity.of(source.path)?.isSameItem(original) == true)
    }

    @Test func interruptedTagCompletionPreservesEarlierTagsOnUndo() async throws {
        let f = try SafetyFixture()
        let source = try f.file("tagged", "contents")
        let original = try #require(FileIdentity.of(source.path))
        _ = try TagStore.add("Earlier", to: source.path, expected: original)
        let log = OperationLog(supportDirectory: f.support)
        let runID = UUID(), entryID = UUID()
        let entry = OperationLog.Entry(id: entryID, position: 0, kind: "addTag", fromPath: source.path,
            tag: "Added", state: .pending, crossVolume: false)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Interrupted tag", entries: [entry])
        try await log.markStarted(entryID, original: original, tagWasPresent: false)
        _ = try TagStore.add("Added", to: source.path, expected: original)
        // Simulate exit after changing the tag and before recording completion.
        let engine = try await f.live()
        let recovered = try #require(try await engine.undoer.lastRun())
        #expect(recovered.entries.first?.outcome == .done)
        #expect(recovered.completion == .cancelled)
        let report = try await engine.undoer.undo(recovered)
        #expect(report.restored == 1)
        #expect(TagStore.names(source.path).contains("Earlier"))
        #expect(!TagStore.names(source.path).contains("Added"))
        #expect(try f.content(source) == "contents")
    }

    @Test func partialUndoRemainsAvailableForRetry() async throws {
        let f = try SafetyFixture(); let engine = try await f.live()
        let first = try f.file("first", "first contents")
        let second = try f.file("second", "second contents")
        let firstMoved = f.root.appendingPathComponent("first-moved")
        let secondMoved = f.root.appendingPathComponent("second-moved")
        let run = try await f.apply(engine, [f.item(.rename(from: first, to: firstMoved)),
                                            f.item(.rename(from: second, to: secondMoved))])
        _ = try f.file("first", "new user file")
        let report = try await engine.undoer.undo(run)
        #expect(report.restored == 1 && report.skipped.count == 1)
        #expect(try f.content(first) == "new user file")
        #expect(try f.content(second) == "second contents")
        #expect(try f.content(firstMoved) == "first contents")
        let persisted = try #require(try await engine.undoer.lastRun())
        #expect(!persisted.isUndone, "A partial undo must not tell the app that nothing remains to undo")
        // Resolve the collision without deleting either file, then retry the same stored run.
        try f.fm.moveItem(at: first, to: f.outside.appendingPathComponent("kept-user-file"))
        let retried = try await engine.undoer.undo(persisted)
        #expect(retried.restored == 1 && retried.skipped.isEmpty)
        #expect(try f.content(first) == "first contents")
    }

    @Test func finishedNeedsRecoveryRunReconcilesStartedMove() async throws {
        let f = try SafetyFixture()
        let source = try f.file("source", "contents")
        let destination = f.root.appendingPathComponent("destination")
        let original = try #require(FileIdentity.of(source.path))
        let log = OperationLog(supportDirectory: f.support)
        let runID = UUID(), entryID = UUID()
        let entry = OperationLog.Entry(id: entryID, position: 0, kind: "rename",
            fromPath: source.path, toPath: destination.path, state: .pending, crossVolume: false)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Interrupted bookkeeping", entries: [entry])
        try await log.markStarted(entryID, original: original)
        // The file move succeeded, but its completion write did not. This is precisely the state
        // PlanApplier's operationLog catch can leave when finishRun(needsRecovery) succeeds later.
        try f.fm.moveItem(at: source, to: destination)
        try await log.finishRun(runID, completion: .needsRecovery)
        let engine = try await f.live()
        let recovered = try #require(try await engine.undoer.lastRun())
        #expect(recovered.entries.first?.outcome == .done,
                "Known moved identity must be reconciled even when the run was closed as needsRecovery")
        let undo = try await engine.undoer.undo(recovered)
        #expect(undo.restored == 1)
        #expect(f.exists(source) && !f.exists(destination))
    }

    @Test func interruptedCrossVolumeUndoKeepsOutstandingCopyVisible() throws {
        let f = try SafetyFixture()
        // A recovery-state unit fixture: the original has been restored and the verified copy
        // still exists. It does not claim to perform a physical cross-volume copy.
        let original = try f.file("original", "contents")
        let copy = try f.file("remaining-copy", "contents")
        let identity = try #require(FileIdentity.of(original.path))
        let snapshot = try #require(FileSnapshot.of(copy.path))
        let entry = OperationLog.Entry(id: UUID(), position: 0, kind: "move", fromPath: original.path,
            toPath: copy.path, state: .undoing, device: identity.device, inode: identity.inode,
            resultIdentity: snapshot, crossVolume: true)
        let state = Recovery.settleUndo(entry)
        #expect(state != .undone, "Undo still owes cleanup of the verified copy; it must not be forgotten")
        #expect(try f.content(original) == "contents" && f.content(copy) == "contents")
    }

    @Test func interruptedTrashWithUnknownLocationReportsUncertainty() throws {
        let f = try SafetyFixture()
        let source = try f.file("source-\(UUID().uuidString)", "contents")
        let identity = try #require(FileIdentity.of(source.path))
        let unknownLocation = f.outside.appendingPathComponent("kept-contents")
        try f.fm.moveItem(at: source, to: unknownLocation)
        // Models loss of the destination-location write; this is not a real Trash integration test.
        let entry = OperationLog.Entry(id: UUID(), position: 0, kind: "trash", fromPath: source.path,
            state: .started, device: identity.device, inode: identity.inode, crossVolume: false)
        let settled = Recovery.settle(entry)
        #expect(settled.state == .needsRecovery)
        #expect(try f.content(unknownLocation) == "contents")
    }

    @Test func processExitReleasesMutationLease() async throws {
        let f = try SafetyFixture()
        let ready = f.base.appendingPathComponent("lease-ready")
        let release = f.base.appendingPathComponent("lease-release")
        let child = try ChildProbe(filter: "ReliabilityChildEntryPoints/holdLease",
                                   environment: ["SQUAREDAWAY_RELIABILITY_LEASE_FIXTURE": f.base.path])
        defer { if child.isRunning { child.kill(); child.waitForExit() } }
        let deadline = Date().addingTimeInterval(5)
        while !f.exists(ready) && child.isRunning && Date() < deadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        try #require(f.exists(ready), "child did not acquire the lease")
        let folder = f.support.appendingPathComponent("Journal")
        do {
            let unexpected = try MutationLease.acquire(in: folder)
            unexpected.release()
            Issue.record("second process acquired a held mutation lease")
        } catch { #expect((error as? SquaredAwayError) == .busy) }
        try Data().write(to: release)
        let exitDeadline = Date().addingTimeInterval(5)
        while child.isRunning && Date() < exitDeadline { try await Task.sleep(nanoseconds: 1_000_000) }
        try #require(!child.isRunning, "lease child did not exit promptly")
        #expect(child.exitCode == 86)
        let reclaimed = try MutationLease.acquire(in: folder)
        reclaimed.release()
    }
}

@Suite(.enabled(if: ProcessInfo.processInfo.environment["SQUAREDAWAY_RELIABILITY_LEASE_FIXTURE"] != nil))
struct ReliabilityChildEntryPoints {
    @Test func holdLease() async throws {
        let base = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SQUAREDAWAY_RELIABILITY_LEASE_FIXTURE"]))
        let temp = try #require(ProcessInfo.processInfo.environment["SQUAREDAWAY_TEST_TEMP_ROOT"])
        try #require(base.resolvingSymlinksInPath().path.hasPrefix(URL(fileURLWithPath: temp).resolvingSymlinksInPath().path + "/SquaredAwaySafety-"))
        let lease = try MutationLease.acquire(in: base.appendingPathComponent("support/Journal"))
        try Data().write(to: base.appendingPathComponent("lease-ready"))
        let deadline = Date().addingTimeInterval(8)
        while !FileManager.default.fileExists(atPath: base.appendingPathComponent("lease-release").path) && Date() < deadline {
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        withExtendedLifetime(lease) { _exit(86) } // kernel must release the lock without Swift defers
    }
}
