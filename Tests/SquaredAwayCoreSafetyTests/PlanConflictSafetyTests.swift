import Foundation
import Testing
@testable import SquaredAwayCore

/// Cross-item conflicts in one preview, with ordinary names. Regression cover for the conflict pass
/// rewritten in 38cafdc (hash-set ancestor walk instead of pairwise comparison): the preview must
/// still block the later item, and after apply every fixture file exists exactly once.
@Suite(.serialized)
struct PlanConflictSafetyTests {
    private func contents(_ f: SafetyFixture) throws -> [String] {
        var found: [String] = []
        for case let url as URL in f.fm.enumerator(at: f.root, includingPropertiesForKeys: [.isRegularFileKey])! {
            if (try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { found.append(try f.content(url)) }
        }
        return found.sorted()
    }

    @Test(arguments: ["F/x.txt", "f/x.txt"])
    func destinationInsideAFolderAnotherItemRenamesIsBlocked(spelling: String) async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let folder = try f.folder("F")
        _ = try f.file("inside.txt", "INSIDE", under: folder)
        let x = try f.file("x.txt", "X")
        let preview = try await e.planner.plan(manual: [
            .rename(from: folder, to: f.root.appendingPathComponent("G")),
            .move(from: x, to: f.root.appendingPathComponent(spelling)),
        ], roots: [f.root])
        try #require(preview.items.count == 2)
        #expect(!preview.items[0].isBlocked)
        #expect(preview.items[1].isBlocked, "issues: \(preview.items[1].issues)")
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.filter { $0.outcome == .done }.count == 1)
        #expect(try f.content(x) == "X", "the blocked item must stay where it was")
        #expect(try contents(f) == ["INSIDE", "X"])
        await e.roots.stopAccessingAll()
    }

    @Test func destinationInsideAnEarlierItemsDestinationIsBlocked() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let folder = try f.folder("A")
        _ = try f.file("inside.txt", "INSIDE", under: folder)
        let b = try f.file("b.txt", "B")
        let preview = try await e.planner.plan(manual: [
            .rename(from: folder, to: f.root.appendingPathComponent("D")),
            .move(from: b, to: f.root.appendingPathComponent("D/b.txt")),
        ], roots: [f.root])
        try #require(preview.items.count == 2)
        #expect(!preview.items[0].isBlocked)
        #expect(preview.items[1].isBlocked, "issues: \(preview.items[1].issues)")
        _ = try await e.applier.apply(preview, progress: { _ in })
        #expect(try f.content(b) == "B")
        #expect(try contents(f) == ["B", "INSIDE"])
        await e.roots.stopAccessingAll()
    }

    /// A file that matches a rule but cannot get its new name (here the result is longer than 255
    /// bytes) must still appear in the preview, blocked, with a reason. Leaving it out tells the user
    /// nothing about a file their rule matched.
    @Test func matchedItemWithImpossibleNameIsShownBlockedNotDropped() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        _ = try f.file("short.txt", "S")
        let long = try f.file(String(repeating: "a", count: 250) + ".txt", "L")
        let preview = try await f.plan(e, .rename(template: "{name}-sorted.{ext}"), conditions: [.extensionIn(["txt"])])
        let sources = preview.items.map { operationSource($0.op).lastPathComponent }
        #expect(sources.contains("short.txt"))
        #expect(sources.contains(long.lastPathComponent),
                "the matched long-named file is missing from the preview (\(preview.items.count) item(s) shown)")
        #expect(preview.items.first { operationSource($0.op).lastPathComponent == long.lastPathComponent }?.isBlocked == true)
        #expect(try f.content(long) == "L")
        await e.roots.stopAccessingAll()
    }

    /// The rewrite exists for large plans: many items aimed at one name must still leave exactly one
    /// winner in the preview and lose nothing on apply.
    @Test func manyItemsOneDestinationKeepExactlyOneWinnerAndLoseNothing() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        for i in 0..<300 { _ = try f.file("item-\(i).txt", "payload-\(i)") }
        let preview = try await f.plan(e, .rename(template: "same.txt"))
        #expect(preview.items.count == 300)
        #expect(preview.items.filter { !$0.isBlocked }.count == 1)
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.filter { $0.outcome == .done }.count == 1)
        #expect(try contents(f) == (0..<300).map { "payload-\($0)" }.sorted())
        await e.roots.stopAccessingAll()
    }
}
