import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Undo preview against the real undo, at the same moment, on random runs whose steps depend on each other.
// THE HARD RULE (chief, 2026-11-28, AS-025): the preview must never promise more than undo then does. A step the
// preview lists without a blocked reason, which undo then skips, is an over-promise and fails this test.
// The other direction (preview says "cannot", undo restores it) is the careful side: counted and printed, not failed.
//
// Each case: a small tree, one manual plan of several steps written against the tree as it is BEFORE the run, so
// that some steps depend on others once applied (tag a file then rename it; change a file inside a folder then
// rename or move the folder; move a file into a folder then rename that folder). After the run the disk is
// sometimes disturbed (an original place re-occupied, a moved item removed or replaced, an item locked, a folder made
// read-only), so that blocked steps and
// steps that depend on a blocked step both occur. Then: preview, then undo, nothing in between.
// Knobs: SQUAREDAWAY_SEC_FUZZ_PREVIEW_CASES (default 120), SQUAREDAWAY_SEC_SEED.

@Suite("Undo preview vs undo, fuzzed", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct UndoPreviewFuzzTests {

    @Test(.timeLimit(.minutes(15)))
    func thePreviewNeverPromisesMoreThanUndoDoes() async throws {
        let seed = fuzzSeed(); var g = SplitMix64(seed: seed)
        let cases = Env.int("SQUAREDAWAY_SEC_FUZZ_PREVIEW_CASES", 120)
        func pick(_ n: Int) -> Int { Int(g.next() % UInt64(max(n, 1))) }
        var ran = 0, stepsSeen = 0, overPromises = 0, underPromises = 0, blockedSeen = 0, disturbed = 0

        for caseIndex in 0..<cases {
            let f = try SecFixture("preview-fuzz")
            let files = (0..<6).map { "f\($0).txt" }, folders = (0..<3).map { "d\($0)" }
            for name in files { try f.file(name, "file \(name)") }
            for folder in folders { for x in 0..<2 { try f.file("\(folder)/x\(x).txt", "inside \(folder)") } }
            let e = try await f.live()
            func at(_ relative: String) -> URL { f.root.appendingPathComponent(relative) }

            // Steps, all written against the tree as it is now.
            var ops: [PlanItem.Op] = [], described: [String] = []
            var fresh = 0
            for _ in 0..<(4 + pick(4)) {
                switch pick(7) {
                case 0:
                    let name = files[pick(files.count)]; fresh += 1
                    ops.append(.rename(from: at(name), to: at("n\(fresh).txt"))); described.append("rename \(name) -> n\(fresh).txt")
                case 1:
                    let folder = folders[pick(folders.count)]; fresh += 1
                    ops.append(.rename(from: at(folder), to: at("e\(fresh)"))); described.append("rename \(folder)/ -> e\(fresh)/")
                case 2:
                    let name = files[pick(files.count)], folder = folders[pick(folders.count)]
                    ops.append(.move(from: at(name), to: at("\(folder)/\(name)"))); described.append("move \(name) -> \(folder)/")
                case 3:
                    let a = pick(folders.count), b = (a + 1 + pick(folders.count - 1)) % folders.count
                    ops.append(.move(from: at(folders[a]), to: at("\(folders[b])/\(folders[a])"))); described.append("move \(folders[a])/ -> \(folders[b])/")
                case 4:
                    let name = files[pick(files.count)]
                    ops.append(.addTag(url: at(name), tag: "T\(pick(3))")); described.append("tag \(name)")
                case 5:
                    let inner = "\(folders[pick(folders.count)])/x\(pick(2)).txt"
                    ops.append(.addTag(url: at(inner), tag: "T\(pick(3))")); described.append("tag \(inner)")
                default:
                    let inner = "\(folders[pick(folders.count)])/x\(pick(2)).txt"; fresh += 1
                    let renamed = (inner as NSString).deletingLastPathComponent + "/y\(fresh).txt"
                    ops.append(.rename(from: at(inner), to: at(renamed))); described.append("rename \(inner) -> \(renamed)")
                }
            }
            let plan = try await e.planner.plan(manual: ops, roots: [f.root])
            let run = try await e.applier.apply(plan, progress: { _ in })
            let done = run.entries.filter { $0.outcome == .done }
            guard !done.isEmpty else { await e.roots.stopAccessingAll(); continue }

            // Sometimes disturb the tree after the run, so some steps can no longer be put back.
            var disturbance = "none"
            var unlock: [() -> Void] = []          // locks and read-only folders are lifted again after undo
            if pick(2) == 0 {
                let victim = done[pick(done.count)]
                switch pick(6) {
                case 3:      // the item the step left behind is locked (Finder's Locked box), file or folder
                    if let to = victim.toPath, chflags(to, UInt32(UF_IMMUTABLE)) == 0 { unlock.append { _ = chflags(to, 0) }; disturbance = "locked \(to)" }
                case 4:      // the folder that holds the item now is read-only
                    if let to = victim.toPath {
                        let parent = (to as NSString).deletingLastPathComponent
                        if chmod(parent, 0o555) == 0 { unlock.append { _ = chmod(parent, 0o755) }; disturbance = "read-only \(parent)" }
                    }
                case 5:      // the folder the item goes back to is read-only
                    let parent = (victim.fromPath as NSString).deletingLastPathComponent
                    if chmod(parent, 0o555) == 0 { unlock.append { _ = chmod(parent, 0o755) }; disturbance = "read-only \(parent)" }
                case 0:      // the original place is taken by something else
                    if !f.exists(URL(fileURLWithPath: victim.fromPath)), f.exists(URL(fileURLWithPath: victim.fromPath).deletingLastPathComponent()) {
                        let fd = open(victim.fromPath, O_CREAT | O_EXCL | O_WRONLY, 0o600); if fd >= 0 { close(fd); disturbance = "occupied \(victim.fromPath)" }
                    }
                case 1:      // the item the step left behind is gone (files only: a folder may hold other steps' items)
                    if let to = victim.toPath { var st = stat(); if lstat(to, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, unlink(to) == 0 { disturbance = "removed \(to)" } }
                default:     // the item the step left behind was replaced by a different file with the same name
                    if let to = victim.toPath { var st = stat(); if lstat(to, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, unlink(to) == 0 {
                        let fd = open(to, O_CREAT | O_EXCL | O_WRONLY, 0o600); if fd >= 0 { close(fd); disturbance = "replaced \(to)" } } }
                }
                if disturbance != "none" { disturbed += 1 }
            }

            // Same moment: preview, then undo, nothing in between.
            let preview = try await e.undoer.undoPreview(for: run)
            let report = try await e.undoer.undo(run)
            unlock.forEach { $0() }
            let listed = Set(preview.entries.map(\.id)), blocked = Set(preview.blocked.keys)
            let skipped = Set(report.skipped.map(\.id))
            let promised = listed.subtracting(blocked)
            let over = promised.intersection(skipped), under = blocked.subtracting(skipped)
            ran += 1; stepsSeen += listed.count; blockedSeen += blocked.count
            overPromises += over.count; underPromises += under.count

            func line(_ id: UUID) -> String {
                let entry = preview.entries.first { $0.id == id } ?? report.skipped.first { $0.id == id }
                let reason = report.skipped.first { $0.id == id }?.message ?? ""
                return "\(entry?.kind ?? "?") \(entry?.fromPath.replacingOccurrences(of: f.root.path, with: "") ?? "?") <- \(entry?.toPath?.replacingOccurrences(of: f.root.path, with: "") ?? "-") [undo: \(reason.replacingOccurrences(of: f.root.path, with: ""))]"
            }
            #expect(over.isEmpty, """
                OVER-PROMISE, seed \(seed) case \(caseIndex): the preview listed these as able to be put back and undo skipped them:
                \(over.map(line).joined(separator: "\n"))
                steps: \(described.joined(separator: "; "))
                disturbance: \(disturbance)
                """)
            #expect(skipped.isSubset(of: listed), "seed \(seed) case \(caseIndex): undo skipped a step the preview did not list at all")
            #expect(report.restored == listed.count - skipped.count, "seed \(seed) case \(caseIndex): undo restored \(report.restored), the preview's list minus what undo skipped is \(listed.count - skipped.count)")
            if !under.isEmpty && underPromises <= 3 {
                print("note: careful-side miss, seed \(seed) case \(caseIndex): preview said cannot, undo put it back: \(under.map { id in "\(line(id)) [preview: \((preview.blocked[id] ?? "").replacingOccurrences(of: f.root.path, with: ""))]" }.joined(separator: " | ")); steps: \(described.joined(separator: "; ")); disturbance: \(disturbance)")
            }
            await e.roots.stopAccessingAll()
        }
        print("undo preview fuzz, seed \(seed): \(ran) runs, \(stepsSeen) undo steps, \(blockedSeen) blocked in previews, \(disturbed) runs disturbed; OVER-promises \(overPromises), careful-side misses \(underPromises)")
        #expect(ran >= cases / 2, "only \(ran) of \(cases) cases produced a run with a finished step")
        #expect(blockedSeen > 0, "no preview blocked anything: the cases are not exercising blocked steps")
    }

    // The same hard rule against something the preview's checks may not look at: places the user (or Finder's
    // "Locked" box) made unwritable after the run. Each case: one small run, then a lock or a read-only folder,
    // then preview and the real undo at the same moment. A step listed as able to be put back that undo then
    // skips is an over-promise.
    @Test func lockedOrReadOnlyPlacesAreNotPromised() async throws {
        struct Case { let name: String; let ops: (SecFixture) throws -> [PlanItem.Op]; let lock: (SecFixture) -> [(String, () -> Void)] }
        func chmodPath(_ path: String, _ mode: mode_t) -> (String, () -> Void) { _ = chmod(path, mode); return (path, { _ = chmod(path, 0o755) }) }
        func lockPath(_ path: String) -> (String, () -> Void) { _ = chflags(path, UInt32(UF_IMMUTABLE)); return (path, { _ = chflags(path, 0) }) }
        let cases: [Case] = [
            Case(name: "the renamed file is locked (Finder's Locked box)",
                 ops: { f in [.rename(from: try f.file("a.txt", "a"), to: f.root.appendingPathComponent("b.txt"))] },
                 lock: { f in [lockPath(f.root.appendingPathComponent("b.txt").path)] }),
            Case(name: "the folder now holding the moved file is read-only",
                 ops: { f in try f.dir("sub"); return [.move(from: try f.file("a.txt", "a"), to: f.root.appendingPathComponent("sub/a.txt"))] },
                 lock: { f in [chmodPath(f.root.appendingPathComponent("sub").path, 0o555)] }),
            Case(name: "the folder the file came from is read-only",
                 ops: { f in [.move(from: try f.file("sub/a.txt", "a"), to: f.root.appendingPathComponent("a.txt"))] },
                 lock: { f in [chmodPath(f.root.appendingPathComponent("sub").path, 0o555)] }),
            Case(name: "the tagged file is read-only",
                 ops: { f in [.addTag(url: try f.file("a.txt", "a"), tag: "Red")] },
                 lock: { f in [chmodPath(f.root.appendingPathComponent("a.txt").path, 0o444)] }),
            Case(name: "a tagged file inside a renamed folder, and the folder is locked (two dependent steps)",
                 ops: { f in [.addTag(url: try f.file("sub/note.txt", "n"), tag: "Red"), .rename(from: f.root.appendingPathComponent("sub"), to: f.root.appendingPathComponent("sub2"))] },
                 lock: { f in [lockPath(f.root.appendingPathComponent("sub2").path)] }),
        ]
        var summary: [String] = []
        for c in cases {
            let f = try SecFixture("preview-locked")
            let ops = try c.ops(f)
            let e = try await f.live()
            let run = try await e.applier.apply(try await e.planner.plan(manual: ops, roots: [f.root]), progress: { _ in })
            try #require(run.entries.count == ops.count && run.entries.allSatisfy { $0.outcome == .done }, "\(c.name): fixture run did not complete: \(run.entries.map(\.outcome))")
            let unlock = c.lock(f)
            let preview = try await e.undoer.undoPreview(for: run)
            let report = try await e.undoer.undo(run)
            unlock.forEach { $0.1() }      // so the fixture can be removed
            let promised = Set(preview.entries.map(\.id)).subtracting(preview.blocked.keys)
            let skipped = report.skipped
            let over = skipped.filter { promised.contains($0.id) }
            summary.append("\(c.name): preview promised \(promised.count) of \(preview.entries.count), undo restored \(report.restored), skipped \(skipped.count)")
            // SEC-051 (Low), as found on de02c94: all five cases over-promised, because the shared check looked at where
            // things are and who they are, not at whether they may be changed. Fixed in 64e523c.
            #expect(over.isEmpty, """
                OVER-PROMISE, \(c.name): the preview listed \(over.count) step(s) as able to be put back and undo skipped them:
                \(over.map { "\($0.kind) \(URL(fileURLWithPath: $0.fromPath).lastPathComponent): \(($0.message ?? "").replacingOccurrences(of: f.root.path, with: ""))" }.joined(separator: "\n"))
                """)
            // What must hold today and after any fix: a locked or read-only place loses nothing.
            #expect(report.restored + skipped.count == preview.entries.count, "\(c.name): undo neither restored nor skipped a step")
            await e.roots.stopAccessingAll()
        }
        print("locked / read-only places:\n  " + summary.joined(separator: "\n  "))
    }

    // The other side of SEC-051: undo shares the new check, so a check that is too strict would make undo refuse what
    // it could put back, and the preview would agree with it. These are read-only things the system still lets
    // you move: each must be promised AND restored.
    @Test func whatIsReadOnlyButStillMovableIsPutBack() async throws {
        struct Case { let name: String; let ops: (SecFixture) throws -> [PlanItem.Op]; let restrict: (SecFixture) -> (() -> Void) }
        let cases: [Case] = [
            Case(name: "a renamed file made read-only (renaming needs the folder, not the file)",
                 ops: { f in [.rename(from: try f.file("a.txt", "a"), to: f.root.appendingPathComponent("b.txt"))] },
                 restrict: { f in let p = f.root.appendingPathComponent("b.txt").path; _ = chmod(p, 0o444); return { _ = chmod(p, 0o644) } }),
            Case(name: "a moved file made read-only",
                 ops: { f in try f.dir("sub"); return [.move(from: try f.file("a.txt", "a"), to: f.root.appendingPathComponent("sub/a.txt"))] },
                 restrict: { f in let p = f.root.appendingPathComponent("sub/a.txt").path; _ = chmod(p, 0o444); return { _ = chmod(p, 0o644) } }),
            Case(name: "a folder renamed in place and made read-only (it keeps its parent)",
                 ops: { f in try f.file("d/x.txt", "x"); return [.rename(from: f.root.appendingPathComponent("d"), to: f.root.appendingPathComponent("e"))] },
                 restrict: { f in let p = f.root.appendingPathComponent("e").path; _ = chmod(p, 0o555); return { _ = chmod(p, 0o755); _ = chmod(f.root.appendingPathComponent("d").path, 0o755) } }),
        ]
        for c in cases {
            let f = try SecFixture("preview-movable")
            let ops = try c.ops(f)
            let e = try await f.live()
            let run = try await e.applier.apply(try await e.planner.plan(manual: ops, roots: [f.root]), progress: { _ in })
            try #require(run.entries.allSatisfy { $0.outcome == .done }, "\(c.name): fixture run did not complete")
            let lift = c.restrict(f)
            let preview = try await e.undoer.undoPreview(for: run)
            let report = try await e.undoer.undo(run)
            lift()
            #expect(preview.blocked.isEmpty, "\(c.name): the preview refuses it: \(preview.blocked.values.joined(separator: " / ").replacingOccurrences(of: f.root.path, with: ""))")
            #expect(report.restored == run.entries.count, "\(c.name): undo restored \(report.restored) of \(run.entries.count): \(report.skipped.map { ($0.message ?? "").replacingOccurrences(of: f.root.path, with: "") })")
            await e.roots.stopAccessingAll()
        }
    }
}
