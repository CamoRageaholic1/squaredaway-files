import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Entry points that run ONLY inside a child process spawned by `Child.run`, which re-executes this test
// binary with `--filter <name>` and SQUAREDAWAY_SEC_CHILD=<name>. In a normal run they are all skipped.
// A crash, hang or SIGKILL here is observed by the parent, so the suite itself never dies.

let crashRuleSet = RuleSet(name: "Crash", rules: [
    Rule(name: "Move text files", conditions: [.extensionIn(["txt"])], action: .move(toFolder: "moved")),
])

@Suite("Child entry points", .enabled(if: Env.isChild))
struct ChildEntryPoints {
    var f: SecFixture { SecFixture(existingBase: Env.childArg) }

    @Test(.enabled(if: Env.child("childApplyKill")))
    func childApplyKill() async throws {
        let f = self.f
        let e = try await f.relaunch()
        let plan = try await e.planner.plan(ruleSet: crashRuleSet, roots: [f.root])
        let killAt = Env.int("SQUAREDAWAY_SEC_KILL_AT", -1)
        childMark("apply-start")
        _ = try await e.applier.apply(plan) { p in
            if killAt >= 0 && p.completed >= killAt { kill(getpid(), SIGKILL) }
        }
        childMark("apply-end")
    }

    @Test(.enabled(if: Env.child("childUndoKill")))
    func childUndoKill() async throws {
        let e = try await f.relaunch()
        let run = try #require(try await e.undoer.lastRun())
        childMark("undo-start")
        _ = try await e.undoer.undo(run)
        childMark("undo-end")
    }

    /// Case-only renames (two-step through a temporary name) as manual items, killed at item k.
    @Test(.enabled(if: Env.child("childCaseRenameKill")))
    func childCaseRenameKill() async throws {
        let f = self.f
        let e = try await f.relaunch()
        let names = try f.fm.contentsOfDirectory(atPath: f.root.path).filter { $0.hasPrefix("CASE-") }.sorted()
        let ops: [PlanItem.Op] = names.map { n in
            .rename(from: f.root.appendingPathComponent(n), to: f.root.appendingPathComponent(n.lowercased()))
        }
        let killAt = Env.int("SQUAREDAWAY_SEC_KILL_AT", -1)
        childMark("apply-start")
        _ = try await f.applyOps(e, ops) { p in
            if killAt >= 0 && p.completed >= killAt { kill(getpid(), SIGKILL) }
        }
        childMark("apply-end")
    }

    @Test(.enabled(if: Env.child("childRestoreAfterTamper")))
    func childRestoreAfterTamper() async throws {
        let f = self.f
        for path in (Env.string("SQUAREDAWAY_SEC_TAMPER") ?? "").split(separator: "\n").map(String.init) {
            var garbage = Data(count: 4096)
            for i in garbage.indices { garbage[i] = UInt8.random(in: 0...255) }
            try garbage.write(to: URL(fileURLWithPath: path))
        }
        do {
            let e = try f.engine()
            _ = try await e.roots.restoreRoots()
            _ = try await e.ruleSets.loadAll()
            _ = try await e.undoer.recentRuns(limit: 10)
        } catch { /* errors are fine; crashes are not */ }
    }

    @Test(.enabled(if: Env.child("childImportFifo")))
    func childImportFifo() async throws {
        let e = try await f.relaunch()
        do { _ = try await e.ruleSets.importRuleSet(from: f.outside.appendingPathComponent("rules.json")) } catch {}
    }

    @Test(.enabled(if: Env.child("childImportDeep")))
    func childImportDeep() async throws {
        let e = try await f.relaunch()
        do { _ = try await e.ruleSets.importRuleSet(from: f.outside.appendingPathComponent("deep.json")) } catch {}
    }

    /// Scans, summarizes and plans over whatever hostile tree the parent built.
    @Test(.enabled(if: Env.child("childScanPlan")))
    func childScanPlan() async throws {
        let f = self.f
        let e = try await f.relaunch()
        // A thrown error is an acceptable answer to a hostile tree. Only a crash, a hang or a negative total is not.
        childMark("scan-start")
        do { _ = try await e.scanner.children(of: f.root) } catch { print("children refused: \(error)") }
        do {
            if let s = try await finalSummary(e, f.root) {
                #expect(s.totalSize >= 0, "summary size went negative: \(s.totalSize)")
                #expect(s.itemCount >= 0)
                print("summary totalSize=\(s.totalSize) itemCount=\(s.itemCount)")
            }
        } catch { print("summary refused: \(error)") }
        let action: RuleAction = Env.string("SQUAREDAWAY_SEC_ACTION") == "rename" ? .rename(template: "{name}-x") : .addTag("SquaredAwaySecTag")
        do { _ = try await e.planner.plan(ruleSet: f.ruleSet(action, hostileConditionsFromEnv()), roots: [f.root]) }
        catch { print("plan refused: \(error)") }
        childMark("scan-end")
    }

    /// Plans with hostile numeric or pattern conditions chosen by the parent. Rejecting the rule is fine.
    @Test(.enabled(if: Env.child("childPlanConditions")))
    func childPlanConditions() async throws {
        let f = self.f
        let e = try await f.relaunch()
        childMark("plan-start")
        do {
            _ = try await e.planner.plan(ruleSet: f.ruleSet(.addTag("t"), hostileConditionsFromEnv(), mode: .any), roots: [f.root])
            childMark("plan-accepted")
        } catch {
            childMark("plan-refused")
            print("plan refused: \(error)")
        }
        childMark("plan-end")
    }

    @Test(.enabled(if: Env.child("childImportFuzz")))
    func childImportFuzz() async throws {
        let f = self.f
        let e = try await f.relaunch()
        let inputs = try f.fm.contentsOfDirectory(atPath: f.outside.path).filter { $0.hasPrefix("fuzz-") }.sorted()
        for name in inputs {
            childMark("import \(name)")
            do { _ = try await e.ruleSets.importRuleSet(from: f.outside.appendingPathComponent(name)) } catch {}
        }
        _ = try await e.ruleSets.loadAll()
    }
}

/// SQUAREDAWAY_SEC_CONDITIONS is a JSON-encoded [Condition].
func hostileConditionsFromEnv() -> [Condition] {
    guard let s = Env.string("SQUAREDAWAY_SEC_CONDITIONS"), let d = s.data(using: .utf8),
          let c = try? JSONDecoder().decode([Condition].self, from: d) else { return [.isKind(.file)] }
    return c
}

func conditionsEnv(_ c: [Condition]) -> [String: String] {
    ["SQUAREDAWAY_SEC_CONDITIONS": String(decoding: (try? JSONEncoder().encode(c)) ?? Data(), as: UTF8.self)]
}
