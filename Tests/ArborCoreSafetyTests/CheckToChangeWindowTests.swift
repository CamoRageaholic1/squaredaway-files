import Darwin
import Foundation
import SQLite3
import Testing
@testable import ArborCore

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
}

/// Minimal lock box for cross-thread flags in tests.
final class Mutex<T>: @unchecked Sendable {
    private var value: T; private let lock = NSLock()
    init(_ v: T) { value = v }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ v: T) { lock.lock(); value = v; lock.unlock() }
}
