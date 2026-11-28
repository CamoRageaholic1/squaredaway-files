import Darwin
import Foundation
import Testing
@testable import ArborCore

// Two applies at once, two engines (two app instances) on one support directory, cancellation mid-apply,
// and the engine racing a process that creates the destination.

@Suite("Concurrency", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct ConcurrencyTests {

    // SEC-027: the same plan applied twice concurrently acts on each item exactly once and loses nothing.
    @Test func twoConcurrentAppliesOfOnePlan() async throws {
        let f = try SecFixture("double"); let e = try await f.live()
        try f.dir("moved")
        var items: [PlanItem] = []
        for i in 0..<200 {
            let src = try f.file("c\(i)", "c\(i)")
            items.append(f.item(.move(from: src, to: f.root.appendingPathComponent("moved/c\(i)"))))
        }
        let plan = Plan(roots: [f.root], items: items)
        async let first = e.applier.apply(plan, progress: { _ in })
        async let second = e.applier.apply(plan, progress: { _ in })
        let runs = try await [first, second]
        for i in 0..<200 {
            let a = f.exists(f.root.appendingPathComponent("c\(i)")), b = f.exists(f.root.appendingPathComponent("moved/c\(i)"))
            #expect(a != b, "c\(i) is in \(a && b ? "both places" : "neither place")")
        }
        let done = runs.flatMap(\.entries).filter { $0.outcome == .done }.count
        #expect(done == 200, "\(done) done entries for 200 moves (an item was applied twice or lost)")
        for run in runs.reversed() { _ = try await e.undoer.undo(run) }
        for i in 0..<200 { #expect(f.content(f.root.appendingPathComponent("c\(i)")) == "c\(i)") }
    }

    // SEC-028: two engines (two app instances) on one support directory apply at the same time.
    @Test func twoEnginesShareOneSupportDirectory() async throws {
        let f = try SecFixture("twoapps")
        let a = try await f.live()
        let b = try await f.relaunch()
        try f.dir("moved")
        func items(_ prefix: String) throws -> [PlanItem] {
            try (0..<150).map { i in
                let src = try f.file("\(prefix)\(i)", "\(prefix)\(i)")
                return f.item(.move(from: src, to: f.root.appendingPathComponent("moved/\(prefix)\(i)")))
            }
        }
        let ia = try items("a"), ib = try items("b")
        async let runA = f.apply(a, ia)
        async let runB = f.apply(b, ib)
        let (ra, rb) = try await (runA, runB)
        let c = try await f.relaunch()
        let recent = try await c.undoer.recentRuns(limit: 10)
        #expect(recent.contains { $0.id == ra.id }, "run from instance A missing from the shared log")
        #expect(recent.contains { $0.id == rb.id }, "run from instance B missing from the shared log")
        if let db = sqliteFiles(in: f.support).first, let probe = SQLiteProbe(db.path, readOnly: true) {
            #expect(probe.scalar("PRAGMA integrity_check") == "ok")
        }
        #expect(ra.entries.filter { $0.outcome == .done }.count + rb.entries.filter { $0.outcome == .done }.count == 300)
    }

    // SEC-029: cancelling mid-apply leaves the log and the disk in agreement, and undo restores everything.
    @Test func cancellationMidApplyKeepsLogAndDiskInAgreement() async throws {
        let f = try SecFixture("cancel"); let e = try await f.live()
        try f.dir("moved")
        let count = 1_500
        var items: [PlanItem] = []
        for i in 0..<count {
            let src = try f.file("k\(i)", "k\(i)")
            items.append(f.item(.move(from: src, to: f.root.appendingPathComponent("moved/k\(i)"))))
        }
        let reached = DispatchSemaphore(value: 0)
        let flag = CancelFlag()
        let task = Task {
            try await f.apply(e, items) { p in if p.completed >= 50 && flag.mark() { reached.signal() } }
        }
        _ = reached.wait(timeout: .now() + 60)
        task.cancel()
        _ = await task.result
        let moved = (0..<count).filter { f.exists(f.root.appendingPathComponent("moved/k\($0)")) }
        for i in 0..<count {
            let a = f.exists(f.root.appendingPathComponent("k\(i)")), b = f.exists(f.root.appendingPathComponent("moved/k\(i)"))
            #expect(a != b, "k\(i) is in \(a && b ? "both places" : "neither place") after cancel")
        }
        let fresh = try await f.relaunch()
        let run = try #require(try await fresh.undoer.lastRun(), "cancelled run is not in the log")
        let doneNames = Set(run.entries.filter { $0.outcome == .done }.map { URL(fileURLWithPath: $0.fromPath).lastPathComponent })
        let movedNames = Set(moved.map { "k\($0)" })
        #expect(doneNames == movedNames, "log says \(doneNames.count) done, disk shows \(movedNames.count) moved")
        _ = try await fresh.undoer.undo(run)
        for i in 0..<count { #expect(f.content(f.root.appendingPathComponent("k\(i)")) == "k\(i)") }
        print("note: cancelled after \(moved.count) of \(count) moves")
    }

    // SEC-001 at engine level: a process creates the destination while apply runs. Its bytes must survive.
    // The racer is released from the progress callback and spins a random few microseconds, so it lands on
    // both sides of the engine's check. No loss across iterations is evidence, not proof; SEC-001's source
    // check (engineUsesNoReplacePrimitives) decides.
    @Test(.timeLimit(.minutes(10)))
    func destinationCreatedDuringApplyIsNeverReplaced() async throws {
        let f = try SecFixture("enginerace"); let e = try await f.live()
        let iterations = Env.int("ARBOR_SEC_RACE_ITERATIONS", 400)
        var losses = 0
        for i in 0..<iterations {
            let src = try f.file("r\(i)", "SOURCE"), dst = f.root.appendingPathComponent("r\(i)-dst")
            let go = DispatchSemaphore(value: 0), finished = DispatchSemaphore(value: 0)
            let state = RacerResult()
            let spin = Int.random(in: 0...20_000)
            Thread.detachNewThread {
                go.wait()
                var sink = 0; for k in 0..<spin { sink &+= k }
                let fd = open(dst.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
                if fd >= 0 { _ = "RACER".withCString { write(fd, $0, 5) }; close(fd); state.created = true }
                state.sink = sink
                finished.signal()
            }
            let gate = CancelFlag()
            _ = try await f.apply(e, [f.item(.move(from: src, to: dst))]) { _ in if gate.mark() { go.signal() } }
            if gate.mark() { go.signal() } // progress never fired
            finished.wait()
            if state.created && f.content(dst) != "RACER" { losses += 1 }
        }
        #expect(losses == 0, "the engine replaced a racing file's bytes \(losses) times in \(iterations) tries")
    }
}

final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock(); private var fired = false
    /// True exactly once.
    func mark() -> Bool { lock.lock(); defer { lock.unlock() }; if fired { return false }; fired = true; return true }
}

final class RacerResult: @unchecked Sendable { var created = false; var sink = 0 }
