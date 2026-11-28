import Darwin
import Foundation
import SQLite3
import Testing
@testable import SquaredAwayCore

/// The contract asks for each re-check to happen immediately before the change it guards. These
/// tests hold the journal's SQLite write lock from a second connection, so the engine's "started"
/// journal write blocks AFTER its identity re-check and BEFORE the rename. While it is blocked the
/// fixture source is replaced by a different file at the same name. Only this test's disposable
/// fixture is touched; nothing is trashed.
@Suite(.serialized)
struct CheckToChangeWindowTests {
    /// Holds BEGIN IMMEDIATE on the journal until `release()`; the engine's writes wait (busy timeout).
    final class JournalWriteLock: @unchecked Sendable {
        private var db: OpaquePointer?
        init(_ support: URL) throws {
            let path = support.appendingPathComponent("Journal/operations.sqlite").path
            guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
                  sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else {
                throw FixtureError.missingSummary
            }
        }
        func release() { sqlite3_exec(db, "ROLLBACK", nil, nil, nil); sqlite3_close(db); db = nil }
    }

    @Test func sourceReplacedWhileStartIsJournaledIsNotMoved() async throws {
        let f = try SafetyFixture(); let engine = try await f.live()
        let source = try f.file("a.txt", "original")
        let parked = f.root.appendingPathComponent("a-original-parked.txt")
        let destination = f.root.appendingPathComponent("b.txt")
        let preview = try await engine.planner.plan(manual: [.rename(from: source, to: destination)], roots: [f.root])
        try #require(preview.items.count == 1 && !preview.items[0].isBlocked)

        let support = f.support
        let swapped = Mutex(false)
        let run = try await engine.applier.apply(preview, progress: { p in
            guard p.current != nil else { return }
            // Called just before the per-step re-check. Lock the journal now; swap after the check ran.
            guard let lock = try? JournalWriteLock(support) else { return }
            Thread.detachNewThread {
                usleep(200_000)
                // Replace the previewed file with a different one at the same name.
                if rename(source.path, parked.path) == 0, (try? Data("replacement".utf8).write(to: source)) != nil {
                    swapped.set(true)
                }
                usleep(100_000)
                lock.release()
            }
        })
        try #require(swapped.get(), "precondition: the swap happened while the start write was blocked")
        let outcome = try #require(run.entries.first?.outcome)
        // Safe behavior: the replacement was never previewed, so it must stay where it is.
        let atSource = try? f.content(source), atDestination = try? f.content(destination)
        #expect(atSource == "replacement",
                "a file the user never previewed was moved: source now \(String(describing: atSource)), destination \(String(describing: atDestination)), outcome \(outcome)")
        #expect(atDestination != "replacement", "the replacement arrived at the destination")
        #expect(outcome != .done)
        #expect((try? f.content(parked)) == "original")
        await engine.roots.stopAccessingAll()
    }

    /// Same window, grants instead of identity: the folder is removed while the start write is
    /// blocked. The contract wants current grants checked immediately before each change.
    @Test func rootRemovedWhileStartIsJournaledIsNotActedOn() async throws {
        let f = try SafetyFixture(); let engine = try await f.live()
        let source = try f.file("a.txt", "original")
        let destination = f.root.appendingPathComponent("b.txt")
        let preview = try await engine.planner.plan(manual: [.rename(from: source, to: destination)], roots: [f.root])
        try #require(preview.items.count == 1 && !preview.items[0].isBlocked)

        let support = f.support, root = f.root
        let removed = Mutex(false)
        let run = try await engine.applier.apply(preview, progress: { p in
            guard p.current != nil else { return }
            guard let lock = try? JournalWriteLock(support) else { return }
            Task.detached {
                try? await Task.sleep(nanoseconds: 200_000_000)
                if (try? await engine.roots.removeRoot(root)) != nil { removed.set(true) }
                try? await Task.sleep(nanoseconds: 100_000_000)
                lock.release()
            }
        })
        try #require(removed.get(), "precondition: the root was removed while the start write was blocked")
        let outcome = try #require(run.entries.first?.outcome)
        let listing = (try? f.fm.contentsOfDirectory(atPath: f.root.path))?.sorted() ?? ["<unreadable>"]
        let atSource = try? f.content(source)
        let entry = run.entries.first
        #expect(atSource == "original",
                "a file in a folder the user removed was changed: outcome \(outcome), root now \(listing), message \(String(describing: entry?.message))")
        #expect(listing == ["a.txt"])
        #expect(outcome != OperationEntry.Outcome.done)
    }

    /// The identity re-check must be the LAST thing before the rename. The Mover awaits its grants
    /// closure after a journal write; this test swaps the file from inside that closure, so no
    /// timing is involved. Refusing the move is the safe outcome.
    @Test func identityIsCheckedAfterTheLastAwaitBeforeTheRename() async throws {
        let f = try SafetyFixture()
        let source = try f.file("a.txt", "original")
        let parked = f.root.appendingPathComponent("a-parked.txt")
        let destination = f.root.appendingPathComponent("b.txt")
        let expected = try #require(FileIdentity.of(source.path))
        let root = f.root
        var mover = Mover(gate: SafetyGate(grantedRoots: [root]))
        mover.currentGrants = {
            if rename(source.path, parked.path) == 0 { try? Data("replacement".utf8).write(to: source) }
            return [root]
        }
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: expected) }
        catch { /* refusing is the safe outcome */ }
        let atSource = try? f.content(source), atDestination = try? f.content(destination)
        #expect(atSource == "replacement",
                "a file that was never checked was moved: source \(String(describing: atSource)), destination \(String(describing: atDestination))")
        #expect(atDestination == nil)
        #expect((try? f.content(parked)) == "original")
    }
}

/// A journal write that fails must stop the run honestly (needsRecovery), never be folded into an
/// unrelated message. Cross-volume: after the verified copy has its name, the original goes to the
/// Trash and the Trash location is journaled. This test makes exactly that journal write fail
/// (SQLite busy: a second connection takes the write lock the moment the copy gets its final name
/// and keeps it past the engine's 5 s busy timeout). Both volumes are test-owned disk images, so the
/// original lands in the image's Trash. Timing-dependent: if the lock loses the race the test says so
/// and proves nothing (it does not fail the gate on a lost race).
@Suite(.enabled(if: SafetyDiskImage.shared != nil), .serialized)
struct JournalFailureHonestyTests {
    final class DeferredJournalLock: @unchecked Sendable {
        private var db: OpaquePointer?
        init?(_ support: URL) {
            let path = support.appendingPathComponent("Journal/operations.sqlite").path
            guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else { return nil }
        }
        func begin() -> Bool { sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK }
        func release() { sqlite3_exec(db, "ROLLBACK", nil, nil, nil); sqlite3_close(db); db = nil }
    }

    /// Deterministic form of AS-018 (the end-to-end test below depends on a race and can be
    /// inconclusive): the Mover's own "source trashed" journal hook throws. The error must come out
    /// of the move; it must never be turned into the "still at" note.
    @Test func moverPropagatesAJournalFailureAfterTheSourceWasTrashed() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let image = try SafetyDiskImage(megabytes: 64)
        defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-cross-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let source = try f.file("original-\(UUID().uuidString).txt", "contents")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let expected = try #require(FileIdentity.of(source.path))
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let trashedTo = Mutex<String?>(nil)
        mover.onSourceTrashed = { path in
            trashedTo.set(path)
            throw SquaredAwayError.operationLog(reason: "injected journal failure")
        }
        var thrown: Error?
        var note: String?
        do { note = try await moveAsApply(mover, from: source, to: destination, expected: expected) }
        catch { thrown = error }
        let trash = try #require(trashedTo.get(), "precondition: the original reached the Trash step")
        #expect(volume.owns(trash), "the original must be in the test volume's Trash: \(trash)")
        #expect(!f.exists(source))
        #expect(thrown != nil, "the journal failure was swallowed; note: \(String(describing: note))")
        #expect(note?.contains("still at") != true)
        #expect(try f.content(destination) == "contents")
    }

    @Test func failedTrashLocationWriteIsNotReportedAsOriginalStillInPlace() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume); let engine = try await f.live()
        let image = try SafetyDiskImage(megabytes: 64)
        defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-cross-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        try await engine.roots.addRoot(destinationRoot)
        let source = try f.file("original-\(UUID().uuidString).txt", "contents")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let preview = try await engine.planner.plan(manual: [.move(from: source, to: destination)],
                                                    roots: [f.root, destinationRoot])
        try #require(preview.items.first?.issues.contains(.crossVolume) == true)

        let support = f.support
        let locked = Mutex(false)
        let run = try await engine.applier.apply(preview, progress: { p in
            guard p.current != nil, let lock = DeferredJournalLock(support) else { return }
            Thread.detachNewThread {
                let deadline = Date().addingTimeInterval(20)
                var st = stat()
                // The final name appears only after the verified copy was renamed into place.
                while lstat(destination.path, &st) != 0 { if Date() > deadline { lock.release(); return } }
                if lock.begin() { locked.set(true); usleep(5_700_000) }
                lock.release()
            }
        })
        let entry = try #require(run.entries.first)
        let sourceGone = !f.exists(source)
        guard locked.get(), sourceGone, entry.sourceTrashPath == nil else {
            print("note: journal lock did not land between the Trash step and its journal write; inconclusive run")
            await engine.roots.stopAccessingAll()
            return
        }
        // The original IS in the Trash and its location was not journaled.
        #expect(try f.content(destination) == "contents")
        #expect(entry.message?.contains("still at") != true,
                "the step says the original is still in place, but it is gone: \(String(describing: entry.message))")
        #expect(run.completion == .needsRecovery || entry.outcome == .needsRecovery,
                "an unrecorded Trash location must surface as needsRecovery; got \(run.completion), \(entry.outcome)")
        await engine.roots.stopAccessingAll()
    }
}

/// Minimal lock box for cross-thread flags in tests.
final class Mutex<T>: @unchecked Sendable {
    private var value: T; private let lock = NSLock()
    init(_ v: T) { value = v }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ v: T) { lock.lock(); value = v; lock.unlock() }
}
