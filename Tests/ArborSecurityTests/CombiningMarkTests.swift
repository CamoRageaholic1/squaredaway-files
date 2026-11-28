import Darwin
import Foundation
import Testing
@testable import ArborCore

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
