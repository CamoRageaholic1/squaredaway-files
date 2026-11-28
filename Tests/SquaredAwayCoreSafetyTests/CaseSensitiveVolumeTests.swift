import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// A case-sensitive volume is where the engine's case-folding could go wrong: there `Report.txt`
/// and `report.txt` are two different files, and `Root` and `root` are two different folders. The
/// engine folds case when it compares names (the safe direction on the default Mac volume). These
/// tests check that on a real "Case-sensitive APFS" disk image that folding never merges two files
/// and never widens a folder grant. Nothing is trashed; every path is on a test-owned image.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct CaseSensitiveVolumeTests {
    /// One image for the suite's tests; nil (tests report it and stop) when hdiutil cannot make one.
    private func volume() throws -> SafetyDiskImage {
        let image = try SafetyDiskImage(megabytes: 64, caseSensitive: true)
        // Prove the fixture is what it claims before any test relies on it.
        let probe = image.mount.appendingPathComponent("CaseProbe")
        try Data("A".utf8).write(to: probe)
        let lower = image.mount.appendingPathComponent("caseprobe")
        try #require(!FileManager.default.fileExists(atPath: lower.path), "fixture volume is not case-sensitive")
        try FileManager.default.removeItem(at: probe)   // test fixture cleanup only
        return image
    }

    @Test func twoFilesThatDifferOnlyInCaseAreNeverMerged() async throws {
        let image = try volume(); defer { image.detach() }
        let f = try SafetyFixture(on: image); let e = try await f.live()
        let upper = try f.file("Report.txt", "UPPER")
        let lower = try f.file("report.txt", "lower")
        try #require(FileIdentity.of(upper.path)?.inode != FileIdentity.of(lower.path)?.inode)

        // Rename one onto the other's name: a different file is there, so it must be refused.
        let preview = try await e.planner.plan(manual: [.rename(from: upper, to: lower)], roots: [f.root])
        #expect(preview.items.first?.isBlocked == true, "issues: \(String(describing: preview.items.first?.issues))")
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.allSatisfy { $0.outcome != .done })
        #expect(try f.content(upper) == "UPPER")
        #expect(try f.content(lower) == "lower")
        #expect(try f.fm.contentsOfDirectory(atPath: f.root.path).sorted() == ["Report.txt", "report.txt"])
        await e.roots.stopAccessingAll()
    }

    @Test func aRuleNeverCollapsesCaseVariantsIntoOneName() async throws {
        let image = try volume(); defer { image.detach() }
        let f = try SafetyFixture(on: image); let e = try await f.live()
        _ = try f.file("Notes.txt", "UPPER")
        _ = try f.file("notes.txt", "lower")
        // Both match and both would become "NOTES-sorted.txt"-style names that differ only in case.
        let preview = try await f.plan(e, .rename(template: "{name}-sorted.{ext}"), conditions: [.extensionIn(["txt"])])
        let run = try await e.applier.apply(preview, progress: { _ in })
        _ = run
        // Whatever the engine decided (rename both, or block one), both contents must still exist.
        let names = try f.fm.contentsOfDirectory(atPath: f.root.path)
        let contents = try names.map { try f.content(f.root.appendingPathComponent($0)) }.sorted()
        #expect(contents == ["UPPER", "lower"], "after apply the folder holds \(names)")
        await e.roots.stopAccessingAll()
    }

    @Test func aGrantForRootDoesNotCoverItsCaseTwin() async throws {
        let image = try volume(); defer { image.detach() }
        let f = try SafetyFixture(on: image)
        // `f.root` is ".../root". Its case twin is a different folder here and is never granted.
        let twin = f.base.appendingPathComponent("ROOT")
        try f.fm.createDirectory(at: twin, withIntermediateDirectories: false)
        try #require(FileIdentity.of(twin.path)?.inode != FileIdentity.of(f.root.path)?.inode)
        let outsider = twin.appendingPathComponent("outsider.txt")
        try Data("not granted".utf8).write(to: outsider)
        let inside = try f.file("inside.txt", "granted")
        let e = try await f.live()   // grants f.root only

        // 1. An item in the twin folder must not be a valid source.
        let rename = try await e.planner.plan(manual: [.rename(from: outsider, to: twin.appendingPathComponent("renamed.txt"))],
                                              roots: [f.root])
        #expect(rename.items.first?.isBlocked == true, "issues: \(String(describing: rename.items.first?.issues))")
        _ = try await e.applier.apply(rename, progress: { _ in })
        #expect((try? f.content(outsider)) == "not granted")
        #expect(!f.exists(twin.appendingPathComponent("renamed.txt")))

        // 2. The twin folder must not be a valid destination either.
        let move = try await e.planner.plan(manual: [.move(from: inside, to: twin.appendingPathComponent("inside.txt"))],
                                            roots: [f.root])
        #expect(move.items.first?.isBlocked == true, "issues: \(String(describing: move.items.first?.issues))")
        _ = try await e.applier.apply(move, progress: { _ in })
        #expect(try f.content(inside) == "granted")
        #expect(try f.fm.contentsOfDirectory(atPath: twin.path) == ["outsider.txt"])
        await e.roots.stopAccessingAll()
    }

    @Test func aCaseOnlyRenameStillWorksAndUndoes() async throws {
        let image = try volume(); defer { image.detach() }
        let f = try SafetyFixture(on: image); let e = try await f.live()
        let source = try f.file("draft.txt", "contents")
        let original = try #require(FileIdentity.of(source.path))
        let target = f.root.appendingPathComponent("Draft.txt")
        let preview = try await e.planner.plan(manual: [.rename(from: source, to: target)], roots: [f.root])
        try #require(preview.items.first?.isBlocked == false, "issues: \(String(describing: preview.items.first?.issues))")
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.first?.outcome == .done)
        #expect(try f.fm.contentsOfDirectory(atPath: f.root.path) == ["Draft.txt"])
        #expect(FileIdentity.of(target.path)?.isSameItem(original) == true)
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(try f.fm.contentsOfDirectory(atPath: f.root.path) == ["draft.txt"])
        #expect(try f.content(source) == "contents")
        await e.roots.stopAccessingAll()
    }
}
