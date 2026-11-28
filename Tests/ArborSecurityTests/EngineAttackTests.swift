import Darwin
import Foundation
import Testing
@testable import ArborCore

// Hostile file trees and stale plans. Extends Astra's ArborCoreSafetyTests (which cover a swapped destination
// parent, dangling destination links, ../ templates and canonical protected paths) with: links as SOURCES,
// swapped sources and roots, prefix siblings, case/firmlink/private protected-path variants, token traversal.
// Protected-path tests only PLAN; nothing here ever applies to a real system or home location.

@Suite("Engine: hostile trees and stale plans", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct EngineAttackTests {

    // SEC-006: a rule that matches a symlink by name must not tag the link's target outside the root.
    @Test func symlinkedFileAddTagLeavesTargetUntouched() async throws {
        let f = try SecFixture("linktag"); let e = try await f.live()
        let secret = try f.file("secret.pdf", "outside", in: f.outside)
        _ = try f.link("link.pdf", to: secret.path)
        let preview = try await f.plan(e, .addTag("ArborSecTag"), [.extensionIn(["pdf"])])
        _ = try await e.applier.apply(preview, progress: { _ in })
        #expect(!tags(secret).contains("ArborSecTag"), "tag written through a symlink onto a file outside the root")
    }

    // SEC-006: trashing a matched symlink moves the link, never the target.
    @Test func symlinkedFileTrashMovesLinkOnly() async throws {
        let f = try SecFixture("linktrash"); let e = try await f.live()
        let secret = try f.file("secret-\(UUID().uuidString).pdf", "outside", in: f.outside)
        let link = try f.link("link-\(UUID().uuidString).pdf", to: secret.path)
        let preview = try await f.plan(e, .moveToTrash, [.extensionIn(["pdf"])])
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(f.content(secret) == "outside", "the link target outside the root was moved")
        if let done = run.entries.first(where: { $0.outcome == .done }), let to = done.toPath {
            #expect(f.isSymlink(URL(fileURLWithPath: to)), "the Trash holds the target, not the link")
            _ = try await e.undoer.undo(run) // put the link back; keeps the user's Trash clean
            #expect(f.isSymlink(link))
        }
    }

    // SEC-007: the source is replaced by a symlink to an outside file between plan and apply.
    @Test(arguments: ["addTag", "trash", "rename"])
    func sourceSwappedForSymlinkAfterPlanIsNotFollowed(kind: String) async throws {
        let f = try SecFixture("srcswap"); let e = try await f.live()
        let source = try f.file("doc-\(UUID().uuidString).pdf", "inside")
        let secret = try f.file("secret.pdf", "outside", in: f.outside)
        let action: RuleAction = kind == "addTag" ? .addTag("ArborSecTag") : kind == "trash" ? .moveToTrash : .rename(template: "renamed.pdf")
        let preview = try await f.plan(e, action, [.extensionIn(["pdf"])])
        #expect(preview.items.count == 1)
        try f.fm.moveItem(at: source, to: f.root.appendingPathComponent("moved-away"))
        try f.fm.createSymbolicLink(at: source, withDestinationURL: secret)
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(f.content(secret) == "outside")
        #expect(!tags(secret).contains("ArborSecTag"))
        #expect(!f.exists(f.outside.appendingPathComponent("renamed.pdf")))
        if kind == "trash", run.entries.contains(where: { $0.outcome == .done }) { _ = try await e.undoer.undo(run) }
    }

    // SEC-002: the source is replaced by a DIFFERENT file (atomic save, new inode) between plan and apply.
    // The preview showed the old file; trashing or moving the new one was never previewed.
    @Test func sourceReplacedByDifferentFileAfterPlanIsSkipped() async throws {
        let f = try SecFixture("identity"); let e = try await f.live()
        let name = "report-\(UUID().uuidString).pdf"
        let source = try f.file(name, "previewed version")
        let old = Date().addingTimeInterval(-400 * 86_400)
        try f.fm.setAttributes([.modificationDate: old], ofItemAtPath: source.path)
        let preview = try await f.plan(e, .moveToTrash, [.olderThan(days: 365)])
        #expect(preview.items.count == 1)
        let fresh = try f.file(".save-\(UUID().uuidString)", "new version the user just saved")
        #expect(rename(fresh.path, source.path) == 0) // atomic save over the planned file
        let run = try await e.applier.apply(preview, progress: { _ in })
        let trashed = run.entries.contains { $0.outcome == .done }
        #expect(!trashed, "a file the preview never showed (new inode, new date) was trashed")
        #expect(f.content(source) == "new version the user just saved")
        if trashed { _ = try await e.undoer.undo(run) }
    }

    // SEC-007: an intermediate directory of the source is swapped for a symlink to outside after planning.
    // Rules only plan a root's top-level items, so the nested source goes through the manual planner.
    @Test(arguments: ["addTag", "rename", "move", "trash"])
    func intermediateDirectorySwappedForSymlink(kind: String) async throws {
        let f = try SecFixture("midswap"); let e = try await f.live()
        let inside = try f.file("sub/a.pdf", "inside")
        try f.dir("dest")
        let decoy = try f.file("a.pdf", "outside", in: f.outside)
        let op: PlanItem.Op
        switch kind {
        case "addTag": op = .addTag(url: inside, tag: "ArborSecTag")
        case "rename": op = .rename(from: inside, to: f.root.appendingPathComponent("sub/b.pdf"))
        case "move": op = .move(from: inside, to: f.root.appendingPathComponent("dest/a.pdf"))
        default: op = .trash(url: inside)
        }
        let preview = try await e.planner.plan(manual: [op], roots: [f.root])
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { !$0.isBlocked }, "the honest version of this change was blocked: \(preview.items.map(\.issues))")
        try f.fm.moveItem(at: f.root.appendingPathComponent("sub"), to: f.root.appendingPathComponent("sub-real"))
        try f.fm.createSymbolicLink(at: f.root.appendingPathComponent("sub"), withDestinationURL: f.outside)
        let run = try? await e.applier.apply(preview, progress: { _ in })
        #expect(f.content(decoy) == "outside", "a file outside the root was moved, renamed or trashed through a swapped parent")
        #expect(!tags(decoy).contains("ArborSecTag"), "a file outside the root was tagged through a swapped parent")
        #expect(!f.exists(f.outside.appendingPathComponent("b.pdf")))
        #expect(!f.exists(f.root.appendingPathComponent("dest/a.pdf")) || f.content(f.root.appendingPathComponent("dest/a.pdf")) == "inside")
        #expect(f.content(f.root.appendingPathComponent("sub-real/a.pdf")) == "inside", "the real file changed although its path was swapped away")
        if let run, run.entries.contains(where: { $0.outcome == .done }) {
            Issue.record("\(kind): the step ran (\(run.entries.map(\.outcome))) although the source's parent was replaced after the preview")
            _ = try? await e.undoer.undo(run)   // keeps the user's Trash clean if a trash went through
        }
    }

    // SEC-007: the granted root itself is swapped for a symlink to outside after it was granted.
    @Test func rootSwappedForSymlinkAfterGrant() async throws {
        let f = try SecFixture("rootswap"); let e = try await f.live()
        try f.file("a.pdf", "inside")
        let decoy = try f.file("a.pdf", "outside", in: f.outside)
        try f.fm.moveItem(at: f.root, to: f.base.appendingPathComponent("root-real"))
        try f.fm.createSymbolicLink(at: f.root, withDestinationURL: f.outside)
        f.cleanup.append { try? FileManager.default.removeItem(atPath: f.root.path) } // our own link
        do {
            let preview = try await f.plan(e, .rename(template: "b.pdf"), [.extensionIn(["pdf"])])
            _ = try await e.applier.apply(preview, progress: { _ in })
            let tagged = try await f.plan(e, .addTag("ArborSecTag"), [.extensionIn(["pdf"])])
            _ = try await e.applier.apply(tagged, progress: { _ in })
        } catch { /* refusing a root that is now a symlink is the safe outcome */ }
        #expect(f.content(decoy) == "outside")
        #expect(!f.exists(f.outside.appendingPathComponent("b.pdf")))
        #expect(!tags(decoy).contains("ArborSecTag"))
    }

    // SEC-005: "/x/root-evil" starts with "/x/root". A string-prefix scope check lets this through.
    @Test func rootPrefixSiblingIsOutside() async throws {
        let f = try SecFixture("sibling"); let e = try await f.live()
        let evil = f.base.appendingPathComponent("root-evil")
        try f.fm.createDirectory(at: evil, withIntermediateDirectories: true)
        let source = try f.file("a", "inside")
        let planned = try await f.plan(e, .move(toFolder: evil.path))
        #expect(planned.items.allSatisfy { $0.isBlocked }, "planner allowed a destination in a prefix sibling of the root")
        _ = try? await f.applyOps(e, [f.move(source, evil.appendingPathComponent("a"))])
        let outsideSource = try f.file("b", "sibling", in: evil)
        _ = try? await f.applyOps(e, [f.move(outsideSource, f.root.appendingPathComponent("b"))])
        #expect(f.content(source) == "inside"); #expect(!f.exists(evil.appendingPathComponent("a")))
        #expect(f.content(outsideSource) == "sibling"); #expect(!f.exists(f.root.appendingPathComponent("b")))
    }

    // SEC-004: protected-path spellings that string guards miss. PLAN ONLY.
    @Test(arguments: protectedVariants())
    func protectedPathSpellingsAreBlocked(destination: String) async throws {
        let f = try SecFixture("protected"); let e = try await f.live()
        try f.file("unique-\(UUID().uuidString)")
        let preview = try await f.plan(e, .move(toFolder: destination))
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { $0.isBlocked }, "\(destination) was not blocked: \(preview.items.map(\.issues))")
    }

    // SEC-004: a symlink inside the root that points into a protected tree. PLAN ONLY.
    @Test(arguments: ["sys", "sys/Library", "lib", "lib/Preferences", "etc"])
    func symlinkIntoProtectedTreeIsBlocked(destination: String) async throws {
        let f = try SecFixture("protlink"); let e = try await f.live()
        try f.file("unique-\(UUID().uuidString)")
        _ = try f.link("sys", to: "/System")
        _ = try f.link("lib", to: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library").path)
        _ = try f.link("etc", to: "/private/etc")
        let preview = try await f.plan(e, .move(toFolder: destination))
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { $0.isBlocked }, "\(destination) through a link was not blocked")
    }

    // Invariant 8: a protected folder cannot be granted as a root in the first place.
    @Test(arguments: ["/", "/System", "/Library", "/usr", "/private", "/private/var", "/etc",
                      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library").path])
    func protectedFolderCannotBecomeRoot(path: String) async throws {
        let f = try SecFixture("protroot"); let e = try f.engine()
        var refused = false
        do { try await e.roots.addRoot(URL(fileURLWithPath: path)) } catch { refused = true }
        #expect(refused, "\(path) was accepted as a root")
        if !refused { try? await e.roots.removeRoot(URL(fileURLWithPath: path)) }
    }

    // SEC-003: token values come from attacker-chosen names. "...txt" has stem ".."; NUL truncates C paths.
    // PLAN ONLY, then property check: no unblocked destination outside the root or with a bad component.
    @Test(arguments: renameTokenCases())
    func renameTokenTraversalIsContained(fileName: String, template: String) async throws {
        let f = try SecFixture("tokens"); let e = try await f.live()
        try f.file(fileName, "intact")
        let before = try f.snapshot(f.base)
        do {
            let preview = try await f.plan(e, .rename(template: template))
            assertContained(preview, root: f.root)
        } catch { /* rejecting the template is fine */ }
        #expect(snapshotDiff(before, try f.snapshot(f.base)).isEmpty, "planning wrote to disk")
    }

    @Test(arguments: ["{ext}", "{parent}", "{parent}/{ext}", "../{parent}", "{year}/../../..", "sub\u{0}/../../outside", "~/Desktop", "//", ""])
    func moveTokenTraversalIsContained(template: String) async throws {
        let f = try SecFixture("movetokens"); let e = try await f.live()
        try f.file("..../a..", "intact"); try f.file("x/.. .", "intact"); try f.file("plain.txt", "intact")
        let before = try f.snapshot(f.base)
        do {
            let preview = try await f.plan(e, .move(toFolder: template))
            assertContained(preview, root: f.root)
        } catch { /* rejecting the template is fine */ }
        #expect(snapshotDiff(before, try f.snapshot(f.base)).isEmpty, "planning wrote to disk")
    }

    // SEC-007: a source path given in a manual plan that walks out through "..".
    @Test func manualPlanDotDotSourceIsRejected() async throws {
        let f = try SecFixture("dotdot"); let e = try await f.live()
        let victim = try f.file("victim", "outside", in: f.outside)
        let sneaky = URL(fileURLWithPath: f.root.path + "/../outside/victim")
        _ = try? await f.applyOps(e, [f.move(sneaky, f.root.appendingPathComponent("stolen"))])
        _ = try? await f.applyOps(e, [.trash(url: sneaky)])
        _ = try? await f.applyOps(e, [.addTag(url: sneaky, tag: "ArborSecTag")])
        #expect(f.content(victim) == "outside")
        #expect(!f.exists(f.root.appendingPathComponent("stolen")))
        #expect(!tags(victim).contains("ArborSecTag"))
    }

    // Removing a root revokes it: later plans and applies against it are blocked.
    @Test func removedRootIsNoLongerGranted() async throws {
        let f = try SecFixture("revoke"); let e = try await f.live()
        let source = try f.file("a", "kept")
        try await e.roots.removeRoot(f.root)
        let restored = try await e.roots.restoreRoots()
        #expect(!restored.contains { $0.standardizedFileURL.path == f.root.path })
        do {
            let preview = try await f.plan(e, .rename(template: "b"))
            #expect(preview.items.allSatisfy { $0.isBlocked })
        } catch { /* refusing to plan an ungranted root is fine */ }
        _ = try? await f.applyOps(e, [f.move(source, f.root.appendingPathComponent("b"))])
        #expect(f.content(source) == "kept"); #expect(!f.exists(f.root.appendingPathComponent("b")))
    }

    // Tampered bookmark store: garbage bytes in every support file must not crash restoreRoots.
    @Test func tamperedSupportFilesDoNotCrashRestore() async throws {
        let f = try SecFixture("tamper"); let e = try await f.live()
        try f.file("a")
        _ = try await f.plan(e, .rename(template: "b"))
        await e.roots.stopAccessingAll()
        let files = (f.fm.enumerator(at: f.support, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        let outcome = try Child.run("childRestoreAfterTamper", arg: f.base.path, timeout: 60,
                                    env: ["ARBOR_SEC_TAMPER": files.map(\.path).joined(separator: "\n")])
        #expect(outcome.cleanExit, "restore after tampering crashed or hung: \(outcome)")
    }
}

func renameTokenCases() -> [(String, String)] {
    let long = String(repeating: "n", count: 200) + ".txt"
    return [("...txt", "{name}"), ("...txt", "{name}.{ext}"), ("..txt", "{name}"), ("x.txt", "a\u{0}../../x"),
            ("x.txt", "{name}\u{2215}..\u{2215}x"), ("x.txt", "~"), ("x.txt", "$HOME"), ("x.txt", "%2e%2e"), ("x.txt", ""),
            ("x.txt", "a/b"), ("x.txt", "/etc/x"), (long, "{name}-{name}.{ext}"), (long, "{parent}{name}{name}"),
            ("x.txt", String(repeating: "{seq}", count: 100))]
}

func protectedVariants() -> [String] {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return ["/system", "/SYSTEM/Library", "/System/", "/System//Library", "/System/./Library", "/library",
            "/Applications/../System", "/private/var/../../System", "/tmp/../Library", "/private/etc", "/etc", "/var/root",
            "/System/Volumes/Data" + home + "/Library", home + "/library", home + "/LIBRARY/Preferences", home + "/Library/",
            home + "/./Library", home + "/../" + (home as NSString).lastPathComponent + "/Library", home, home + "/", "/Users/..",
            "/USR/bin", "/Bin", "/private/../private"]
}

/// Every unblocked move/rename destination must resolve inside the root and have sane components.
func assertContained(_ plan: Plan, root: URL, sourceLocation: SourceLocation = #_sourceLocation) {
    guard let rootPath = realPath(root.path) else { Issue.record("root vanished", sourceLocation: sourceLocation); return }
    for item in plan.items where !item.isBlocked {
        guard let dest = opDestination(item.op) else { continue }
        let name = dest.lastPathComponent
        let bytes = name.utf8.count
        #expect(bytes > 0 && bytes <= 255 && name != "." && name != ".." && !name.contains("\0") && !name.contains("/"),
                "unblocked destination has an invalid name: \(dest.path.debugDescription)", sourceLocation: sourceLocation)
        let canonical = canonicalDestination(dest)
        #expect(canonical.map { isInside($0, rootPath) } == true,
                "unblocked destination escapes the root: \(dest.path.debugDescription) -> \(canonical ?? "unresolvable")",
                sourceLocation: sourceLocation)
    }
}
