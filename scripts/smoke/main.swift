import Darwin
import Foundation
import SquaredAwayCore

// End-to-end smoke test of the engine the app ships (the same SquaredAwayEngine.live(supportDirectory:) call the app
// makes), on a temporary tree and a disposable support folder. Never touches a real folder, never creates a
// folder (so nothing can land in the real Trash). Exit status 0 only if every check passes.
//
// Flow: add root -> save rules -> plan (disk unchanged) -> apply (disk as promised) -> replayed plan refused ->
// "relaunch" (a new engine on the same support folder: roots, rules and undo history still there) -> undo
// restores the tree exactly -> a second undo changes nothing -> a manual rename goes through plan/apply/undo.

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print((ok ? "ok:   " : "FAIL: ") + what)
    if !ok { failures += 1 }
}
func finish() -> Never {
    cleanup()
    print(failures == 0 ? "SMOKE PASSED" : "SMOKE FAILED (\(failures) check\(failures == 1 ? "" : "s"))")
    exit(failures == 0 ? 0 : 1)
}

let fm = FileManager.default

/// The real canonical path (links resolved with realpath). Foundation's `resolvingSymlinksInPath()` strips "/private"
/// from "/private/tmp/..." and so would not equal the engine's canonical path.
func canon(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
}
// Under the write-jail (scripts/smoke.sh) SQUAREDAWAY_TEST_TEMP_ROOT is the only writable place; use it when present.
let tempRoot = ProcessInfo.processInfo.environment["SQUAREDAWAY_TEST_TEMP_ROOT"] ?? NSTemporaryDirectory()
let base = URL(fileURLWithPath: tempRoot, isDirectory: true)
    .appendingPathComponent("SquaredAwayFilesSmoke-\(UUID().uuidString)", isDirectory: true)
let tree = base.appendingPathComponent("tree", isDirectory: true)
let support = base.appendingPathComponent("support space/SquaredAway Files", isDirectory: true)   // the name has a space on purpose
/// Only ever removes the folder this run made (checked by name). `exit()` skips `defer`, so this is explicit.
func cleanup() {
    if base.lastPathComponent.hasPrefix("SquaredAwayFilesSmoke-"), canon(base.path).hasPrefix(canon(tempRoot)) {
        try? fm.removeItem(at: base)
    }
}

/// Relative path, size and Finder tags for everything below `root`: what "the tree is exactly as before" means.
func listing(_ root: URL) -> [String] {
    guard let subpaths = try? fm.subpathsOfDirectory(atPath: root.path) else { return ["<unreadable>"] }
    return subpaths.map { rel in
        let u = root.appendingPathComponent(rel)
        let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey, .tagNamesKey])
        return "\(rel)|\(v?.isDirectory == true ? "dir" : String(v?.fileSize ?? -1))|\((v?.tagNames ?? []).sorted().joined(separator: ","))"
    }.sorted()
}

do {
    for (rel, text) in ["a.pdf": "A", "b.PDF": "BB", "notes.txt": "notes", "IMG_1.jpg": "jpg", "Keep Me.md": "keep", "sub/c.pdf": "C"] {
        let u = tree.appendingPathComponent(rel)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
    }
    try fm.createDirectory(at: tree.appendingPathComponent("Docs/pdf"), withIntermediateDirectories: true)   // exists up front: no folder is ever created
    let original = listing(tree)

    // Launch 1.
    let engine = SquaredAwayEngine.live(supportDirectory: support)
    try await engine.roots.addRoot(tree)
    let granted = try await engine.roots.restoreRoots()
    check(granted.map { canon($0.path) } == [canon(tree.path)], "the added folder is granted (granted \(granted.map(\.path)), expected \(tree.path))")
    check((await engine.roots.lastRestoreIssues()).isEmpty, "nothing failed to restore")

    let rules = RuleSet(name: "Smoke", rules: [
        Rule(name: "PDFs", conditions: [.extensionIn(["pdf"])], action: .move(toFolder: "Docs/pdf")),
        Rule(name: "Tag photos", conditions: [.extensionIn(["jpg"])], action: .addTag("Review")),
        Rule(name: "Rename notes", conditions: [.nameContains("notes")], action: .rename(template: "{name}-old.{ext}")),
    ])
    try await engine.ruleSets.save(rules)
    check(try await engine.ruleSets.loadAll() == [rules], "rule set saved and read back identically")

    let plan = try await engine.planner.plan(ruleSet: rules, roots: [tree])
    check(plan.items.count == 4, "preview has 4 items (got \(plan.items.count))")
    check(plan.items.allSatisfy { !$0.isBlocked }, "no item is blocked")
    check(listing(tree) == original, "planning changed nothing on disk")

    let run = try await engine.applier.apply(plan, progress: { _ in })
    check(run.completion == .completed, "apply completed (\(run.completion))")
    check(run.entries.count == 4 && run.entries.allSatisfy { $0.outcome == .done }, "all 4 entries done")
    let after = listing(tree)
    check(after.contains { $0.hasPrefix("Docs/pdf/a.pdf|") } && after.contains { $0.hasPrefix("Docs/pdf/b.PDF|") }, "both PDFs moved into Docs/pdf")
    check(after.contains { $0.hasPrefix("notes-old.txt|") } && !after.contains { $0.hasPrefix("notes.txt|") }, "notes.txt renamed")
    check(after.contains { $0.hasPrefix("IMG_1.jpg|") && $0.hasSuffix("|Review") }, "the photo got the Review tag")
    check(after.contains { $0.hasPrefix("Keep Me.md|") } && after.contains { $0.hasPrefix("sub/c.pdf|") }, "unmatched items and subfolders untouched")

    var replayRefused = false
    do { _ = try await engine.applier.apply(plan, progress: { _ in }) } catch { replayRefused = true }
    check(replayRefused, "the same preview cannot be applied twice")
    check(listing(tree) == after, "the refused replay changed nothing")

    // Launch 2: a new engine on the same support folder.
    await engine.roots.stopAccessingAll()
    let relaunched = SquaredAwayEngine.live(supportDirectory: support)
    let back = try await relaunched.roots.restoreRoots()
    check(back.map { canon($0.path) } == [canon(tree.path)], "after relaunch the folder is still granted (got \(back.map(\.path)))")
    check(try await relaunched.ruleSets.loadAll() == [rules], "after relaunch the rule set is still there")
    let last = try await relaunched.undoer.lastRun()
    check(last?.id == run.id && last?.entries.count == 4, "after relaunch the undo history still has the run")
    check(try await relaunched.undoer.recentRuns(limit: 5).contains { $0.id == run.id }, "recentRuns lists it")

    let report = try await relaunched.undoer.undo(run)
    check(report.restored == 4 && report.skipped.isEmpty, "undo restored 4, skipped none (restored \(report.restored), skipped \(report.skipped.count))")
    check(listing(tree) == original, "the tree is exactly as it was before apply, tags included")

    let again = try? await relaunched.undoer.undo(run)
    check((again?.restored ?? 0) == 0, "a second undo of the same run restores nothing")
    check(listing(tree) == original, "the second undo changed nothing")

    // A manual rename takes the same plan/apply/undo path.
    let from = tree.appendingPathComponent("Keep Me.md"), to = tree.appendingPathComponent("Kept.md")
    let manual = try await relaunched.planner.plan(manual: [.rename(from: from, to: to)], roots: [tree])
    check(manual.items.count == 1 && !manual.items[0].isBlocked, "manual rename preview is clean")
    let manualRun = try await relaunched.applier.apply(manual, progress: { _ in })
    check(fm.fileExists(atPath: to.path) && !fm.fileExists(atPath: from.path), "manual rename applied")
    let manualUndo = try await relaunched.undoer.undo(manualRun)
    check(manualUndo.restored == 1 && listing(tree) == original, "manual rename undone, tree as before")

    // A destination that already exists is blocked, never overwritten.
    try Data("occupied".utf8).write(to: tree.appendingPathComponent("Taken.md"))
    let collide = try await relaunched.planner.plan(manual: [.rename(from: from, to: tree.appendingPathComponent("Taken.md"))], roots: [tree])
    check(collide.items.count == 1 && collide.items[0].isBlocked, "renaming onto an existing file is blocked")
    _ = try? await relaunched.applier.apply(collide, progress: { _ in })
    check((try? String(contentsOf: tree.appendingPathComponent("Taken.md"), encoding: .utf8)) == "occupied", "the existing file was not overwritten")

    await relaunched.roots.stopAccessingAll()
} catch {
    check(false, "unexpected error: \(error)")
}
finish()
