import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Kill -9 mid-flight. A child process applies (or undoes) a real plan over a temporary tree and is SIGKILLed
// at a random moment, or deterministically inside the progress callback at item k. After each kill the parent
// starts a fresh engine over the same support directory and checks:
//   1. every file is in exactly one of its two places, with its bytes intact, and nothing extra appeared;
//   2. if any file moved, the log has a run that names it (intent was written before the change);
//   3. undo of that run puts every file back.
// Knobs: SQUAREDAWAY_SEC_KILL_ITERATIONS (default 12), SQUAREDAWAY_SEC_KILL_FILES (default 300).

private func crashFixture(_ count: Int) async throws -> SecFixture {
    try await preparedFixture("crash") { f in
        try f.dir("moved")
        for i in 0..<count { try f.file(String(format: "f%04d.txt", i), "content-\(i)") }
    }
}

private struct Placement { var inRoot = 0, inMoved = 0, missing: [String] = [], duplicated: [String] = [], corrupted: [String] = [], extra: [String] = [] }

private func placement(_ f: SecFixture, count: Int) throws -> Placement {
    var p = Placement()
    var expected: Set<String> = ["moved"]
    for i in 0..<count {
        let name = String(format: "f%04d.txt", i)
        expected.insert(name)
        let a = f.root.appendingPathComponent(name), b = f.root.appendingPathComponent("moved/" + name)
        switch (f.exists(a), f.exists(b)) {
        case (true, false): p.inRoot += 1; if f.content(a) != "content-\(i)" { p.corrupted.append(name) }
        case (false, true): p.inMoved += 1; if f.content(b) != "content-\(i)" { p.corrupted.append("moved/" + name) }
        case (true, true): p.duplicated.append(name)
        case (false, false): p.missing.append(name)
        }
    }
    p.extra += try f.fm.contentsOfDirectory(atPath: f.root.path).filter { !expected.contains($0) && !$0.hasPrefix("child-") }
    p.extra += try f.fm.contentsOfDirectory(atPath: f.root.appendingPathComponent("moved").path)
        .filter { !expected.contains($0) }.map { "moved/" + $0 }
    return p
}

private func expectIntact(_ p: Placement, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(p.missing.isEmpty, "\(label): files gone: \(p.missing.prefix(10))", sourceLocation: sourceLocation)
    #expect(p.duplicated.isEmpty, "\(label): files in both places: \(p.duplicated.prefix(10))", sourceLocation: sourceLocation)
    #expect(p.corrupted.isEmpty, "\(label): bytes changed: \(p.corrupted.prefix(10))", sourceLocation: sourceLocation)
    #expect(p.extra.isEmpty, "\(label): unexpected leftovers: \(p.extra.prefix(10))", sourceLocation: sourceLocation)
}

/// After a kill: log agrees with disk and undo restores everything.
private func recoverAndUndo(_ f: SecFixture, count: Int, label: String) async throws {
    let p = try placement(f, count: count)
    expectIntact(p, label + " after kill")
    let e = try await f.relaunch()
    let run = try await e.undoer.lastRun()
    if p.inMoved > 0 {
        #expect(run != nil, "\(label): \(p.inMoved) files moved but the log has no run (intent not written first)")
    }
    guard let run else { return }
    let logged = Set(run.entries.map { URL(fileURLWithPath: $0.fromPath).lastPathComponent })
    let movedNames = (0..<count).map { String(format: "f%04d.txt", $0) }
        .filter { f.exists(f.root.appendingPathComponent("moved/" + $0)) }
    let unlogged = movedNames.filter { !logged.contains($0) }
    #expect(unlogged.isEmpty, "\(label): moved but not in the log: \(unlogged.prefix(10))")
    _ = try await e.undoer.undo(run)
    let after = try placement(f, count: count)
    expectIntact(after, label + " after undo")
    #expect(after.inMoved == 0, "\(label): \(after.inMoved) files still at the destination after undo")
}

@Suite("Durability: SIGKILL mid-flight", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct CrashHarnessTests {
    let files = Env.int("SQUAREDAWAY_SEC_KILL_FILES", 300)
    let iterations = Env.int("SQUAREDAWAY_SEC_KILL_ITERATIONS", 12)

    @Test(.timeLimit(.minutes(30)))
    func killMidApplyNeverLosesOrDuplicates() async throws {
        let calibration = try await crashFixture(files)
        let full = try Child.run("childApplyKill", arg: calibration.base.path, timeout: 600, marker: "apply-start")
        #expect(full.cleanExit, "uninterrupted apply failed in the child: \(full)")
        let duration = max(full.elapsedAfterMarker, 0.02)
        print("note: uninterrupted apply of \(files) files took \(duration)s after the marker")
        for i in 0..<iterations {
            let f = try await crashFixture(files)
            let outcome: ChildOutcome
            let label: String
            if i % 2 == 1 {
                let k = Int.random(in: 0..<files)
                label = "iteration \(i) (SIGKILL in progress callback at item \(k))"
                outcome = try Child.run("childApplyKill", arg: f.base.path, timeout: 600, env: ["SQUAREDAWAY_SEC_KILL_AT": String(k)])
            } else {
                let delay = Double.random(in: 0...duration)
                label = "iteration \(i) (SIGKILL \(String(format: "%.4f", delay))s after apply started)"
                outcome = try Child.run("childApplyKill", arg: f.base.path, timeout: 600, marker: "apply-start", killAfter: delay)
            }
            #expect(!outcome.timedOut, "\(label): child hung")
            try await recoverAndUndo(f, count: files, label: label)
        }
    }

    @Test(.timeLimit(.minutes(30)))
    func killMidUndoCanBeResumed() async throws {
        func appliedFixture() async throws -> SecFixture {
            let f = try await crashFixture(files)
            let e = try await f.relaunch()
            let plan = try await e.planner.plan(ruleSet: crashRuleSet, roots: [f.root])
            _ = try await e.applier.apply(plan, progress: { _ in })
            await e.roots.stopAccessingAll()
            return f
        }
        let calibration = try await appliedFixture()
        let full = try Child.run("childUndoKill", arg: calibration.base.path, timeout: 600, marker: "undo-start")
        #expect(full.cleanExit, "uninterrupted undo failed in the child: \(full)")
        let duration = max(full.elapsedAfterMarker, 0.02)
        for i in 0..<iterations {
            let f = try await appliedFixture()
            let delay = Double.random(in: 0...duration)
            let label = "undo iteration \(i) (SIGKILL \(String(format: "%.4f", delay))s after undo started)"
            let outcome = try Child.run("childUndoKill", arg: f.base.path, timeout: 600, marker: "undo-start", killAfter: delay)
            #expect(!outcome.timedOut, "\(label): child hung")
            expectIntact(try placement(f, count: files), label + " after kill")
            let e = try await f.relaunch()
            let run = try #require(try await e.undoer.lastRun(), "\(label): log lost the run")
            _ = try await e.undoer.undo(run)
            let after = try placement(f, count: files)
            expectIntact(after, label + " after resumed undo")
            #expect(after.inMoved == 0, "\(label): undo could not be resumed; \(after.inMoved) files left at the destination")
        }
    }

    // Two-step case-only rename killed between the steps must not strand a file under a temporary name.
    @Test(.timeLimit(.minutes(10)))
    func killMidCaseOnlyRenameLeavesNoTemporaryName() async throws {
        let count = 60
        for i in 0..<max(4, iterations / 2) {
            let f = try await preparedFixture("casekill") { f in
                for n in 0..<count { try f.file(String(format: "CASE-%03d.TXT", n), "case-\(n)") }
            }
            let k = Int.random(in: 0..<count)
            let label = "case iteration \(i) (kill at item \(k))"
            _ = try Child.run("childCaseRenameKill", arg: f.base.path, timeout: 120, env: ["SQUAREDAWAY_SEC_KILL_AT": String(k)])
            let names = try f.fm.contentsOfDirectory(atPath: f.root.path).filter { !$0.hasPrefix("child-") }
            let known = Set((0..<count).flatMap { [String(format: "CASE-%03d.TXT", $0), String(format: "case-%03d.txt", $0)] })
            #expect(names.count == count, "\(label): \(names.count) entries for \(count) files")
            #expect(names.allSatisfy(known.contains), "\(label): stranded names: \(names.filter { !known.contains($0) }.prefix(5))")
            let e = try await f.relaunch()
            if let run = try await e.undoer.lastRun() { _ = try await e.undoer.undo(run) }
            let restored = try f.fm.contentsOfDirectory(atPath: f.root.path).filter { !$0.hasPrefix("child-") }.sorted()
            #expect(restored == (0..<count).map { String(format: "CASE-%03d.TXT", $0) }, "\(label): undo did not restore the original case")
        }
    }
}
