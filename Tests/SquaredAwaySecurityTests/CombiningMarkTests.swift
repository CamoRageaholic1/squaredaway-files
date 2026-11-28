import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// SEC-040: "is this path inside that folder" decided with String.hasPrefix.
// Swift compares Strings by extended grapheme cluster. A name that STARTS with a combining character (an accent,
// a vowel sign, a variation selector, a zero-width joiner) fuses with the "/" before it into one Character, so
// "/a/b/\u{0301}x".hasPrefix("/a/b/") is false. APFS accepts such names, and an attacker chooses file names.
// Found when the plan fuzzer generated a file named U+1A18 (Buginese vowel sign) and this suite's own containment
// helper gave the wrong answer.
//
// The protected-path checks below are PURE: they compute on path strings and stat paths that do not exist.
// Nothing is created in, moved to, or changed in any system or home location.

/// Names that begin with a character that attaches to the preceding "/".
let combiningStarts = ["\u{0301}x", "\u{1A18}y", "\u{20DD}z", "\u{FE0F}v", "\u{200D}w", "\u{0308}"]

@Suite("Combining marks: platform fact (no engine needed)")
struct CombiningMarkHazardTests {
    @Test func hazardStringPrefixIsGraphemeBased() {
        for name in combiningStarts {
            let path = "/a/b/" + name
            #expect(!path.hasPrefix("/a/b/"), "Swift changed: hasPrefix now matches across a combining mark; re-evaluate SEC-040")
            #expect(path.utf8.starts(with: "/a/b/".utf8))
        }
    }

    @Test func apfsAcceptsNamesThatStartWithCombiningMarks() throws {
        let f = try SecFixture("combining-names")
        for name in combiningStarts {
            let url = try f.file(name, "x")
            #expect(f.exists(url), "could not create a file named \(name.debugDescription)")
        }
        #expect(try f.fm.contentsOfDirectory(atPath: f.root.path).count == combiningStarts.count)
    }
}

@Suite("SEC-040: inside-checks and combining marks", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct CombiningMarkEngineTests {

    // The one function every "inside" decision goes through.
    @Test(arguments: combiningStarts)
    func pathsIsInsideSeesNamesThatStartWithCombiningMarks(name: String) {
        #expect(Paths.isInside("/a/b/" + name, "/a/b"), "Paths.isInside says /a/b/\(name.debugDescription) is not inside /a/b")
        #expect(Paths.isSameOrInside("/a/b/" + name + "/c", "/a/b"))
        #expect(Paths.isInside("/" + name, "/"))
    }

    // Invariant 8. Pure string checks on paths that do not exist; nothing is touched.
    @Test(arguments: combiningStarts)
    func protectedTreesCoverNamesThatStartWithCombiningMarks(name: String) {
        let home = Paths.realHome
        for tree in ["/System", "/Library", "/usr", "/Applications", home + "/Library"] {
            let item = tree + "/" + name
            #expect(ProtectedPaths.isProtectedItem(item), "\(item.debugDescription) is not treated as protected")
            #expect(ProtectedPaths.isProtectedDropFolder(item), "a new item could be created inside \(item.debugDescription)")
            #expect(ProtectedPaths.isProtectedDestination(item + "/file.txt"), "\((item + "/file.txt").debugDescription) is an allowed destination")
        }
    }

    // (Whether such a folder could be ADDED AS A ROOT is decided by the same isProtectedDropFolder call checked
    // above; proving it end to end would need a real folder inside ~/Library, which this suite never creates.)

    // Self/descendant move: a folder moved into its own subfolder whose name starts with a combining mark.
    @Test(arguments: combiningStarts)
    func folderCannotMoveIntoItsOwnDescendant(name: String) async throws {
        let f = try SecFixture("combining-self"); let e = try await f.live()
        let folder = try f.dir("album")
        try f.file("album/photo.jpg", "keep")
        let before = try f.snapshot(f.root)
        let destination = f.root.appendingPathComponent("album").appendingPathComponent(name).appendingPathComponent("album")
        do {
            let preview = try await e.planner.plan(manual: [.move(from: folder, to: destination)], roots: [f.root])
            #expect(preview.items.allSatisfy { $0.issues.contains(.destinationInsideSource) },
                    "moving a folder into its own descendant \(name.debugDescription) was not flagged: \(preview.items.map(\.issues))")
            _ = try? await e.applier.apply(preview, progress: { _ in })
        } catch { /* refusing to plan it is fine */ }
        let diff = snapshotDiff(before, try f.snapshot(f.root))
        #expect(diff.isEmpty, "the tree changed: \(diff)")
    }

    // Plan conflicts: a destination inside a folder that another item in the same plan trashes or moves away.
    @Test(arguments: combiningStarts)
    func destinationInsideAFolderAnotherItemRemovesIsBlocked(name: String) async throws {
        let f = try SecFixture("combining-conflict"); let e = try await f.live()
        let folder = try f.dir("old"), file = try f.file("note.txt", "keep")
        let inside = folder.appendingPathComponent(name).appendingPathComponent("note.txt")
        let preview = try await e.planner.plan(manual: [.rename(from: folder, to: f.root.appendingPathComponent("older")),
                                                        .move(from: file, to: inside)], roots: [f.root])
        let second = try #require(preview.items.last)
        #expect(second.isBlocked, "a move into a folder that the same plan renames away was not blocked: \(second.issues)")
    }
}

// SEC-044: a REAL ".." the engine cannot see.
// Paths.components / parent / lastComponent split on Characters. In "../\u{0301}x" the second slash is fused with
// the accent, so Swift sees ONE component "../́x" (not ".."), while the kernel splits on bytes and sees "..",
// then "́x". The engine's checks then reason about a path the kernel does not use.
// Everything here stays inside the fixture: the root's parent is the fixture's own base folder, inside the jail.
@Suite("SEC-044: dot-dot hidden behind a combining mark", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct HiddenDotDotTests {
    static let marks = ["\u{0301}", "\u{1A18}", "\u{FE0F}", "\u{200D}"]

    /// Paths below the fixture base that are not inside root/ or support/ (compared on bytes).
    static func outsideRoot(_ f: SecFixture) throws -> [String: SecEntry] {
        try f.snapshot(f.base).filter { key, _ in
            key != "." && key != "./root" && key != "./support" && key != "./outside"
                && !key.utf8.starts(with: "./root/".utf8) && !key.utf8.starts(with: "./support/".utf8)
        }
    }

    // The path arithmetic itself.
    @Test(arguments: marks)
    func pathArithmeticSplitsOnBytes(mark: String) {
        // Byte-level search on purpose: String.contains("/../") would have the very bug under test.
        func hasLiveDotDot(_ s: String) -> Bool { Data(s.utf8).range(of: Data("/../".utf8)) != nil }
        let path = "/a/b/../" + mark + "x"
        #expect(hasLiveDotDot(path))
        #expect(!hasLiveDotDot(Paths.standardized(path)),
                "standardized left a live dot-dot in \(Paths.standardized(path).debugDescription)")
        #expect(Paths.parent("/a/b/" + mark + "x").utf8.elementsEqual("/a/b".utf8),
                "parent of /a/b/<mark>x is \(Paths.parent("/a/b/" + mark + "x").debugDescription)")
        #expect(Paths.lastComponent("/a/b/" + mark + "x").utf8.elementsEqual((mark + "x").utf8),
                "lastComponent of /a/b/<mark>x is \(Paths.lastComponent("/a/b/" + mark + "x").debugDescription)")
    }

    // A manual rename whose new "name" is ../<mark>x: the file must not leave the granted root.
    @Test(arguments: marks)
    func renameCannotLeaveTheRootThroughAHiddenDotDot(mark: String) async throws {
        let f = try SecFixture("hidden-rename"); let e = try await f.live()
        let source = try f.file("a.txt", "inside")
        let before = try Self.outsideRoot(f)
        let sneaky = URL(fileURLWithPath: f.root.path + "/../" + mark + "x")
        do {
            let preview = try await e.planner.plan(manual: [.rename(from: source, to: sneaky)], roots: [f.root])
            assertContained(preview, root: f.root)
            _ = try? await e.applier.apply(preview, progress: { _ in })
        } catch { /* refusing is fine */ }
        let diff = snapshotDiff(before, try Self.outsideRoot(f))
        #expect(diff.isEmpty, "something changed OUTSIDE the granted root: \(diff)")
        #expect(f.content(source) == "inside", "the file left its place")
    }

    // Damage control while SEC-044 is open: if a file does leave the root this way, undo must bring it back.
    // (Once the escape is fixed nothing moves and this only checks that the file stayed.)
    @Test func anEscapedRenameCanAtLeastBeUndone() async throws {
        let f = try SecFixture("hidden-undo"); let e = try await f.live()
        let source = try f.file("a.txt", "inside")
        let sneaky = URL(fileURLWithPath: f.root.path + "/../\u{0301}x")
        var run: OperationRun?
        do {
            let preview = try await e.planner.plan(manual: [.rename(from: source, to: sneaky)], roots: [f.root])
            run = try? await e.applier.apply(preview, progress: { _ in })
        } catch { /* refusing is fine */ }
        if f.content(source) != "inside", let run {
            let report = try await e.undoer.undo(run)
            print("note: SEC-044 escape happened; undo restored \(report.restored), skipped \(report.skipped.map { $0.message ?? "" })")
        }
        #expect(f.content(source) == "inside", "the escaped file could not be brought back by undo")
    }

    // A manual move into ../<mark>x/: nothing may be created outside the granted root.
    @Test(arguments: marks)
    func moveCannotCreateAnythingOutsideTheRoot(mark: String) async throws {
        let f = try SecFixture("hidden-move"); let e = try await f.live()
        let source = try f.file("a.txt", "inside")
        let before = try Self.outsideRoot(f)
        let sneaky = URL(fileURLWithPath: f.root.path + "/../" + mark + "x/a.txt")
        do {
            let preview = try await e.planner.plan(manual: [.move(from: source, to: sneaky)], roots: [f.root])
            assertContained(preview, root: f.root)
            _ = try? await e.applier.apply(preview, progress: { _ in })
        } catch { /* refusing is fine */ }
        let diff = snapshotDiff(before, try Self.outsideRoot(f))
        #expect(diff.isEmpty, "something changed OUTSIDE the granted root: \(diff)")
        #expect(f.content(source) == "inside" || f.exists(f.root.appendingPathComponent(mark + "x/a.txt")), "the file is gone")
    }

    // The same through a RULE (the imported-rule-set attacker): move template "../<mark>x".
    @Test(arguments: marks)
    func ruleTemplateCannotCreateAnythingOutsideTheRoot(mark: String) async throws {
        let f = try SecFixture("hidden-rule"); let e = try await f.live()
        let source = try f.file("a.txt", "inside")
        let before = try Self.outsideRoot(f)
        do {
            let preview = try await f.plan(e, .move(toFolder: "../" + mark + "x"), [.extensionIn(["txt"])])
            assertContained(preview, root: f.root)
            _ = try? await e.applier.apply(preview, progress: { _ in })
        } catch { /* refusing the template is fine */ }
        let diff = snapshotDiff(before, try Self.outsideRoot(f))
        #expect(diff.isEmpty, "a rule changed something OUTSIDE the granted root: \(diff)")
        #expect(f.content(source) == "inside" || !f.exists(source))
    }
}

// SR-B5, last line of defence: FileOps itself must refuse a NAME that is not exactly one component, whatever the
// callers computed. Path arithmetic above it was wrong once (SEC-044); the syscall layer should not depend on it.
// Called directly through @testable; everything stays inside the fixture.
@Suite("SR-B5: FileOps accepts single-component names only", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct FileOpsNameGuardTests {
    @Test(arguments: ["../escaped", "../\u{0301}escaped", "sub/escaped", "..", ".", "a/../../escaped", ""])
    func renameRefusesNamesThatAreNotOneComponent(name: String) throws {
        let f = try SecFixture("fileops-guard")
        try f.file("a.txt", "inside"); try f.dir("sub")
        let before = try f.snapshot(f.base)
        let folder = try FileOps.openFolder(f.root.path)
        var refused = false
        do { try FileOps.renameExclusive(folder, "a.txt", folder, name) } catch { refused = true }
        #expect(refused, "FileOps.renameExclusive accepted the destination name \(name.debugDescription)")
        let diff = snapshotDiff(before, try f.snapshot(f.base))
        #expect(diff.isEmpty, "the tree changed: \(diff)")
    }

    @Test(arguments: ["../a.txt", "sub/../a.txt", "./a.txt"])
    func renameRefusesSourceNamesThatAreNotOneComponent(name: String) throws {
        let f = try SecFixture("fileops-guard-src")
        try f.file("a.txt", "inside"); try f.file("a.txt", "outside the root", in: f.base); try f.dir("sub")
        let before = try f.snapshot(f.base)
        let folder = try FileOps.openFolder(f.root.path)
        var refused = false
        do { try FileOps.renameExclusive(folder, name, folder, "renamed.txt") } catch { refused = true }
        #expect(refused, "FileOps.renameExclusive accepted the source name \(name.debugDescription)")
        let diff = snapshotDiff(before, try f.snapshot(f.base))
        #expect(diff.isEmpty, "the tree changed: \(diff)")
    }
}
