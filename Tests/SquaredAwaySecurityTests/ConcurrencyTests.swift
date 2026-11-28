import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Two applies at once, two engines (two app instances) on one support directory, cancellation mid-apply,
// and the engine racing a process that creates the destination.

@Suite("Concurrency", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct ConcurrencyTests {

    // SEC-027: one engine-issued plan applied twice at once: single use plus the run gate mean each item is
    // acted on at most once; the loser gets busy or invalidPlan; nothing is lost.
    @Test func twoConcurrentAppliesOfOnePlan() async throws {
        let f = try SecFixture("double"); let e = try await f.live()
        try f.dir("moved")
        var ops: [PlanItem.Op] = []
        for i in 0..<200 {
            let src = try f.file("c\(i)", "c\(i)")
            ops.append(f.move(src, f.root.appendingPathComponent("moved/c\(i)")))
        }
        let plan = try await e.planner.plan(manual: ops, roots: [f.root])
        async let first = attempt { try await e.applier.apply(plan, progress: { _ in }) }
        async let second = attempt { try await e.applier.apply(plan, progress: { _ in }) }
        let results = await [first, second]
        let runs = results.compactMap { try? $0.get() }
        #expect(!runs.isEmpty, "both concurrent applies failed: \(results)")
        let movedCount = (0..<200).filter { f.exists(f.root.appendingPathComponent("moved/c\($0)")) }.count
        for i in 0..<200 {
            let a = f.exists(f.root.appendingPathComponent("c\(i)")), b = f.exists(f.root.appendingPathComponent("moved/c\(i)"))
            #expect(a != b, "c\(i) is in \(a && b ? "both places" : "neither place")")
        }
        let done = runs.flatMap(\.entries).filter { $0.outcome == .done }.count
        #expect(done == movedCount, "\(done) done entries for \(movedCount) moved files (applied twice, or unlogged)")
        #expect(runs.count == 1 || runs.flatMap(\.entries).filter { $0.outcome == .done }.count <= 200,
                "the same single-use plan ran twice")
        for run in runs.reversed() { _ = try await e.undoer.undo(run) }
        for i in 0..<200 { #expect(f.content(f.root.appendingPathComponent("c\(i)")) == "c\(i)") }
    }

    // SEC-028: two engines (two app instances) on one support directory apply at the same time. The gate may
    // turn one away as busy; it then succeeds on retry with a fresh preview. The shared log stays intact.
    @Test func twoEnginesShareOneSupportDirectory() async throws {
        let f = try SecFixture("twoapps")
        let a = try await f.live()
        let b = try await f.relaunch()
        try f.dir("moved")
        func ops(_ prefix: String) throws -> [PlanItem.Op] {
            try (0..<150).map { i in
                let src = try f.file("\(prefix)\(i)", "\(prefix)\(i)")
                return f.move(src, f.root.appendingPathComponent("moved/\(prefix)\(i)"))
            }
        }
        let oa = try ops("a"), ob = try ops("b")
        async let runA = attempt { try await f.applyOps(a, oa) }
        async let runB = attempt { try await f.applyOps(b, ob) }
        var (ra, rb) = await (runA, runB)
        if case .failure = ra { ra = await attempt { try await f.applyOps(a, oa) } } // turned away as busy: retry once
        if case .failure = rb { rb = await attempt { try await f.applyOps(b, ob) } }
        let runA2 = try ra.get(), runB2 = try rb.get()
        let c = try await f.relaunch()
        let recent = try await c.undoer.recentRuns(limit: 10)
        #expect(recent.contains { $0.id == runA2.id }, "run from instance A missing from the shared log")
        #expect(recent.contains { $0.id == runB2.id }, "run from instance B missing from the shared log")
        if let db = sqliteFiles(in: f.support).first, let probe = SQLiteProbe(db.path, readOnly: true) {
            #expect(probe.scalar("PRAGMA integrity_check") == "ok")
        }
        #expect(runA2.entries.filter { $0.outcome == .done }.count + runB2.entries.filter { $0.outcome == .done }.count == 300)
    }

    // SR-E2: while one instance holds the run, a second instance is refused at once (busy), never queued
    // and never interleaved.
    @Test func secondInstanceIsRefusedWhileARunIsActive() async throws {
        let f = try SecFixture("busy"); let a = try await f.live(); let b = try await f.relaunch()
        try f.dir("moved")
        let many = try (0..<1_500).map { i in f.move(try f.file("m\(i)", "m"), f.root.appendingPathComponent("moved/m\(i)")) }
        let other = f.move(try f.file("other", "o"), f.root.appendingPathComponent("moved/other"))
        let started = DispatchSemaphore(value: 0), flag = CancelFlag()
        let long = Task { try await f.applyOps(a, many) { _ in if flag.mark() { started.signal() } } }
        _ = started.wait(timeout: .now() + 30)
        let t = Date()
        let second = await attempt { try await f.applyOps(b, [other]) }
        let waited = Date().timeIntervalSince(t)
        let longStillRunning = !(f.exists(f.root.appendingPathComponent("moved/m1499")))
        _ = await long.result
        if longStillRunning {
            if case .success(let run) = second {
                #expect(run.entries.allSatisfy { $0.outcome != .done }, "a second instance changed files during another run")
            }
            #expect(waited < 5, "the second instance waited \(waited)s instead of being refused as busy")
        }
    }

    // SEC-029: cancelling mid-apply leaves the log and the disk in agreement, and undo restores everything.
    @Test func cancellationMidApplyKeepsLogAndDiskInAgreement() async throws {
        let f = try SecFixture("cancel"); let e = try await f.live()
        try f.dir("moved")
        let count = 1_500
        var ops: [PlanItem.Op] = []
        for i in 0..<count {
            let src = try f.file("k\(i)", "k\(i)")
            ops.append(f.move(src, f.root.appendingPathComponent("moved/k\(i)")))
        }
        let reached = DispatchSemaphore(value: 0)
        let flag = CancelFlag()
        let task = Task {
            try await f.applyOps(e, ops) { p in if p.completed >= 50 && flag.mark() { reached.signal() } }
        }
        _ = reached.wait(timeout: .now() + 60)
        task.cancel()
        let result = await task.result
        if case .success(let run) = result {
            #expect(run.completion == .cancelled || run.entries.allSatisfy { $0.outcome == .done },
                    "a cancelled run came back marked \(run.completion)")
        } else {
            Issue.record("cancel threw instead of returning the partial run (contract: return it with .cancelled)")
        }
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
        let iterations = Env.int("SQUAREDAWAY_SEC_RACE_ITERATIONS", 400)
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
            _ = try await f.applyOps(e, [f.move(src, dst)]) { _ in if gate.mark() { go.signal() } }
            if gate.mark() { go.signal() } // progress never fired
            finished.wait()
            if state.created && f.content(dst) != "RACER" { losses += 1 }
        }
        #expect(losses == 0, "the engine replaced a racing file's bytes \(losses) times in \(iterations) tries")
    }
}

func attempt<T>(_ body: () async throws -> T) async -> Result<T, Error> {
    do { return .success(try await body()) } catch { return .failure(error) }
}

final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock(); private var fired = false
    /// True exactly once.
    func mark() -> Bool { lock.lock(); defer { lock.unlock() }; if fired { return false }; fired = true; return true }
}

final class RacerResult: @unchecked Sendable { var created = false; var sink = 0 }
